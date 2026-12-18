extends SceneTree
## Run with --headless --max-fps 120 --script scripts/benchmark_dynamic_cleanup.gd.
## Seed 42, one loaded band, three windows of 120 ticks per distance.
const GENERATOR := preload("res://world/world_generator.gd")
const PLAYER := preload("res://player/player.tscn")
const LOOSE := preload("res://props/scrap.tscn")
const BARREL := preload("res://props/oil_barrel.tscn")
const COPIES := 12

var cohorts: Array[Array] = [[], [], [], []]
var generator: Node3D
var world: Node3D
var anchor: Node3D

func _init() -> void:
	run.call_deferred()

func run() -> void:
	seed(42)
	world = Node3D.new()
	world.set_meta("entity_domain", true)
	root.add_child(world)
	current_scene = world
	anchor = Node3D.new()
	# Keep the synthetic anchor outside POI bounds so no site pins extra bands.
	anchor.position = Vector3(0, 1000, -75)
	world.add_child(anchor)
	generator = GENERATOR.new()
	generator.name = "WorldGenerator"
	generator.world_seed = 42
	generator.player = anchor
	generator.profile = WorldProfile.new()
	generator.profile.chunks_ahead = 0
	generator.profile.chunks_behind = 0
	generator.restoring_entities = true # Suppress unrelated generated actors.
	generator.restore_keys.append(Vector2i(0, 0))
	world.add_child(generator)
	if not await wait_for_band(0):
		quit(1)
		return

	var floor_body := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(28, 1, 10)
	floor_shape.shape = box
	floor_body.add_child(floor_shape)
	var y: float = generator.field.height_at(0, -75) + 4
	floor_body.position = Vector3(0, y - 0.5, -75)
	world.add_child(floor_body)
	var player = PLAYER.instantiate()
	world.add_child(player)
	player.set_physics_process(false)
	var container := WorldEntities.get_container(world)

	for index in COPIES:
		var x := (index - COPIES / 2.0) * 1.8
		add_object(0, LOOSE, container, Vector3(x, y + 0.5, -78))
		add_object(2, BARREL, container, Vector3(x, y + 0.8, -76))
		add_object(3, BARREL, world, Vector3(x, y + 0.8, -74))
		player.global_position = Vector3(x, y, -71)
		player.inventory.add_item("Scrap", false, LOOSE.resource_path)
		var previous_count := container.get_child_count()
		player.drop_item()
		if container.get_child_count() != previous_count + 1:
			push_error("Cleanup benchmark: player drop failed")
			quit(1)
			return
		var dropped := container.get_child(-1) as Item
		dropped.global_position = Vector3(x, y + 0.5, -71)
		dropped.linear_velocity = Vector3.ZERO
		cohorts[1].append(weakref(dropped))
	player.queue_free()

	for band in [0, 4, 12]:
		anchor.position.z = -(band + 0.5) * generator.profile.chunk_length
		if not await wait_for_band(band):
			quit(1)
			return
		for tick in 180: await physics_frame
		for repetition in 3:
			await sample(band, repetition)
	world.queue_free()
	await process_frame
	quit()

func add_object(cohort: int, scene: PackedScene, parent: Node3D, point: Vector3) -> void:
	var body := scene.instantiate() as Item
	body.position = point
	parent.add_child(body)
	cohorts[cohort].append(weakref(body))

func wait_for_band(band: int) -> bool:
	var deadline := Time.get_ticks_msec() + 60000
	while Time.get_ticks_msec() < deadline:
		if not generator.building and generator.active_chunks.size() == 1:
			var active: Dictionary = generator.active_chunks[0]
			if active.key == Vector2i(0, band) and active.node.navigation_ready: return true
		await process_frame
	push_error("Cleanup benchmark: band %d did not settle" % band)
	return false

func sample(band: int, repetition: int) -> void:
	var process_us: Array[float] = []
	var physics_us: Array[float] = []
	var barrel_us: Array[int] = []
	for tick in 120:
		await physics_frame
		process_us.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000000)
		physics_us.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000000)
	for tick in 120:
		await physics_frame
		var started := Time.get_ticks_usec()
		for reference: WeakRef in cohorts[3]:
			var barrel := reference.get_ref() as OilBarrel
			if is_instance_valid(barrel): barrel._physics_process(1.0 / 60.0)
		barrel_us.append(Time.get_ticks_usec() - started)
	process_us.sort()
	physics_us.sort()
	barrel_us.sort()
	var live := PackedInt32Array()
	var scripted := PackedInt32Array()
	var awake := PackedInt32Array()
	for cohort in cohorts:
		var objects: Array = cohort.map(func(reference): return reference.get_ref()).filter(is_instance_valid)
		live.append(objects.size())
		scripted.append(objects.filter(func(body): return body.is_physics_processing()).size())
		awake.append(objects.filter(func(body): return not body.sleeping).size())
	var saved: Array = generator.dormant_items.get(Vector2i.ZERO, [])
	print("CLEANUP band=%d distance_m=%.0f run=%d live=%s scripted=%s awake=%s dormant=%d process_us=%.1f physics_us=%.1f local_barrel_callback_us=%d" % [
		band, band * generator.profile.chunk_length, repetition, live, scripted, awake,
		saved.size(), process_us[60], physics_us[60], barrel_us[60]])
