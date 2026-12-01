extends SceneTree
## --headless --fixed-fps 60 -s res://scripts/benchmark_monsters.gd
## Run in fresh processes. Each reported time is the median of 120 samples.

const RV := preload("res://rv/new_rv.tscn")
const BARREL := preload("res://enemies/barrel_man.tscn")
const RAKER := preload("res://enemies/raker.tscn")
const DETOUR := preload("res://enemies/item_detour.gd")
const SAMPLES := 120

func _init() -> void:
	run.call_deferred()

func run() -> void:
	seed(42)
	print("MONSTERS Godot=%s physics=%s Hz=%d seed=42" % [Engine.get_version_info().string,
		ProjectSettings.get_setting("physics/3d/physics_engine"), Engine.physics_ticks_per_second])
	await barrel_man()
	await apparition()
	await item_detour(false)
	await item_detour(true)
	quit()

func arena() -> Node3D:
	var world := Node3D.new()
	world.set_meta("entity_domain", true)
	root.add_child(world)
	return world

func box(body: CollisionObject3D, size: Vector3) -> void:
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)

func report(label: String, samples: PackedInt64Array) -> void:
	samples.sort()
	var middle := samples.size() >> 1
	print("%s median_ms=%.4f" % [label, (samples[middle - 1] + samples[middle]) / 2000.0])

func barrel_man() -> void:
	var world := arena()
	var shell := RV.instantiate()
	world.add_child(shell)
	var rv: Chassis = shell.get_node("Chassis")
	rv.freeze = true
	var barrels: Array[BarrelMan] = []
	for index in 12:
		var barrel := BARREL.instantiate() as BarrelMan
		barrel.position = Vector3(24.0, 0.0, (index - 6) * 2.0)
		world.add_child(barrel)
		barrel.set_physics_process(false)
		barrels.append(barrel)
	var normal := PackedInt64Array()
	var refresh := PackedInt64Array()
	var surfaces := PackedVector3Array()
	for sample in range(-8, SAMPLES):
		await physics_frame
		var start := Time.get_ticks_usec()
		for barrel in barrels:
			barrel._check_body_contacts()
			barrel._update_proximity_fuse(1.0 / 60.0)
		var elapsed := Time.get_ticks_usec() - start
		if sample >= 0: normal.append(elapsed)
		# Force a topology change before each synchronized burst so this
		# includes the cost of a cold RV hierarchy lookup.
		var marker := Node.new()
		rv.add_child(marker)
		rv.remove_child(marker)
		marker.free()
		start = Time.get_ticks_usec()
		for index in barrels.size():
			var surface := barrels[index]._vehicle_surface(rv)
			if sample == -1: surfaces.append(surface)
		elapsed = Time.get_ticks_usec() - start
		if sample >= 0: refresh.append(elapsed)
	assert(barrels.all(func(barrel: BarrelMan) -> bool: return barrel.phase == BarrelMan.Phase.DISGUISED))
	report("barrel_checks", normal)
	report("barrel_surface", refresh)
	print("barrel_surfaces_hash=%d" % hash(surfaces))
	world.free()

func apparition() -> void:
	var world := arena()
	var observer := Node3D.new()
	world.add_child(observer)
	# Four synthetic bands match the traversal size and light count of the original profile.
	for band_index in 4:
		var band := Node3D.new()
		world.add_child(band)
		for branch_index in 25:
			var branch := Node3D.new()
			band.add_child(branch)
			var count := 126 if band_index * 25 + branch_index < 76 else 125
			for index in count:
				var node: Node3D
				if band_index * 25 + branch_index < 31 and index == 0:
					node = OmniLight3D.new() if branch_index % 2 == 0 else SpotLight3D.new()
				else:
					node = Node3D.new()
				branch.add_child(node)
	var samples := PackedInt64Array()
	for sample in range(-8, SAMPLES):
		await physics_frame
		var start := Time.get_ticks_usec()
		var lights := ApparitionLightExposure.active_lights(observer)
		var elapsed := Time.get_ticks_usec() - start
		assert(lights.size() == 31)
		if sample >= 0: samples.append(elapsed)
	report("apparition_scan", samples)
	world.free()

func item_detour(blocked: bool) -> void:
	var world := arena()
	var floor := StaticBody3D.new()
	floor.position = Vector3(0, -0.5, 0)
	box(floor, Vector3(28, 1, 330))
	world.add_child(floor)
	var rakers: Array[Raker] = []
	for lane in 16:
		var raker := RAKER.instantiate() as Raker
		raker.position = Vector3(-4, -0.25, (lane - 8) * 18)
		world.add_child(raker)
		raker.set_physics_process(false)
		rakers.append(raker)
		if not blocked: continue
		var item := Item.new()
		item.position = raker.position + Vector3(3.25, 1, 0)
		item.is_fixed = true
		item.freeze = true
		box(item, Vector3(1.2, 1.5, 1.25))
		world.add_child(item)
	var directions := PackedVector3Array()
	var paths: Array[PackedVector3Array] = []
	var ordinary := PackedInt64Array()
	var builds := PackedInt64Array()
	await physics_frame
	for sample in range(-8, SAMPLES):
		await physics_frame
		if blocked:
			for raker in rakers: raker.item_detour = DETOUR.new()
			var start := Time.get_ticks_usec()
			for raker in rakers:
				raker.item_detour.direction(raker, raker.global_position + Vector3.RIGHT * 8.0, Vector3.RIGHT)
			var elapsed := Time.get_ticks_usec() - start
			if sample >= 0: builds.append(elapsed)
		var start := Time.get_ticks_usec()
		for raker in rakers:
			var direction: Vector3 = raker.item_detour.direction(raker, raker.global_position + Vector3.RIGHT * 8.0, Vector3.RIGHT)
			if sample == -1:
				directions.append(direction)
				if blocked: paths.append(raker.item_detour._path.duplicate())
		var elapsed := Time.get_ticks_usec() - start
		if sample >= 0: ordinary.append(elapsed)
	if blocked:
		assert(paths.all(func(path: PackedVector3Array) -> bool: return path.size() > 1))
		report("detour_first_builds", builds)
		report("detour_blocked", ordinary)
		print("detour_paths_hash=%d" % hash(paths))
	else:
		for direction in directions: assert(direction == Vector3.RIGHT)
		report("detour_clear", ordinary)
	world.free()
