extends Node3D
## The automatic route uses a moving probe. The interactive scene uses the real RV.
const Streamer := preload("res://tests/support/grid_streamer.gd")
const Wait := preload("res://tests/support/test_wait.gd")
const SCENARIOS := ["Forest", "Fog", "Empty"]
const START := Vector3(75, 0, -75)
var stream := Streamer.new()
var probe := Node3D.new()
var minimum := INF
var peak := 0
var gaps := 0
var misses := 0
var samples := {}
var records := []

func _ready() -> void:
	set_meta("entity_domain", true)
	var scenario := PlaygroundControls.scenario(SCENARIOS[0])
	print("PLAYGROUND scenario=", scenario)
	var controls := PlaygroundControls.new()
	add_child(controls)
	controls.scenarios(SCENARIOS, scenario)
	controls.note("Drive across the grid. Fog adds a distant Slender Speaker.")
	controls.readout("Cell", func(): return str(stream.layout.at(stream.player.global_position, stream.profile)))
	controls.readout("Loaded / queued", func(): return "%d / %d" % [stream.active_chunks.size(), stream.queued.size()])
	controls.readout("Nearest gap", func(): return "%.1f m" % stream.completed_scenery_clearance(stream.player.global_position))
	var sky := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("aec3cd")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("cbd5dc")
	env.ambient_light_energy = 0.55
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = 25 if scenario == "Fog" else 90
	env.fog_depth_end = stream.visibility
	env.fog_density = 1.0
	env.fog_light_color = env.background_color
	sky.environment = env
	add_child(sky)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-46, -28, 0)
	sun.shadow_enabled = true
	add_child(sun)
	add_child(probe)
	probe.position = START
	stream.name = "WorldGenerator"
	stream.empty = scenario == "Empty"
	stream.fog = scenario == "Fog"
	stream.player = probe
	add_child(stream)
	if not await Wait.generator_idle(get_tree(), stream):
		push_error("FAIL: grid did not initialize")
		get_tree().quit(1)
		return
	if "--replay" in OS.get_cmdline_user_args():
		await replay()
		return
	var rv := PlaygroundStage.parked_rv(self, START + Vector3.UP * (stream.field.height_at(START.x, START.z) + 1.8))
	for i in Engine.physics_ticks_per_second: await get_tree().physics_frame
	var aisle := rv.to_global(Vector3(0.25, rv.get_node("Audio").CABIN.position.y + 0.1, 1.65))
	var driver := PlaygroundStage.player(self, aisle, rv.global_rotation.y)
	stream.player = driver
	await get_tree().physics_frame
	rv.set_engine_running(true)
	rv.get_node("DriverSeat").interact_hold(driver)
	print("GRID_DRIVER ready ", driver.global_position)
	if "--headless-check" in OS.get_cmdline_user_args():
		var ready := await Wait.until(get_tree(), func(): return idle() and (not stream.fog or not stream.generated_giant_segments.is_empty()), 30000, true)
		print("GRID_CHECK ready=", ready, " loaded=", stream.active_chunks.size())
		get_tree().quit(0 if ready else 1)

func idle() -> bool:
	return not stream.building and stream.queued.is_empty() and stream.active_chunks.all(func(entry): return entry.node.navigation_ready)

func measure() -> void:
	var point := probe.global_position
	var clearance := stream.completed_scenery_clearance(point)
	minimum = minf(minimum, clearance)
	if clearance < stream.visibility: gaps += 1
	var ray := PhysicsRayQueryParameters3D.create(point + Vector3.UP * 4, point - Vector3.UP * 6, 1)
	if get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
		print("GRID_RAY_MISS point=", point, " clearance=", clearance)
		misses += 1
	peak = maxi(peak, stream.queued.size())
	for entry in stream.active_chunks:
		var chunk: ChunkGenerator = entry.node
		if not chunk.navigation_ready or samples.has(chunk.get_instance_id()): continue
		samples[chunk.get_instance_id()] = true
		var timing := chunk.timing
		var row := {"x": chunk.key.x, "row": chunk.key.y}
		for phase in ["start", "collision", "scenery", "ordinary", "giant"]:
			row[phase] = (timing[phase] - timing.queued) / 1000.0
		records.append(row)

func replay() -> void:
	# Straight, reverse, diagonal through a corner, two sharp turns, return.
	var route := [Vector3(240, 0, 0), Vector3.ZERO, Vector3(-165, 0, 165),
		Vector3(-165, 0, -165), Vector3(165, 0, -165), Vector3.ZERO]
	var peaks := []
	var drained := true
	for lap in 2:
		peak = 0
		for offset: Vector3 in route:
			var goal := START + offset
			var previous := Time.get_ticks_usec()
			while probe.position != goal:
				await get_tree().physics_frame
				var now := Time.get_ticks_usec()
				probe.position = probe.position.move_toward(goal, 20.0 * (now - previous) / 1000000.0)
				previous = now
				measure()
		peaks.append(peak)
		drained = await Wait.until(get_tree(), idle, 30000, true)
		if not drained: break
		measure()
	var file := FileAccess.open("res://.godot/grid-times.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(records, "\t"))
	file.close()
	var ok: bool = drained and misses == 0 and gaps == 0 and peaks.back() <= peaks.front()
	print("GRID_ROUTE cells=%d min_clearance=%.2f gaps=%d misses=%d queue_peaks=%s drained=%s" % [records.size(), minimum, gaps, misses, peaks, drained])
	get_tree().quit(0 if ok else 1)
