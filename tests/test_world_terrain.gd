extends SceneTree
## Sampled v14 landforms, forest generation, and atmosphere contracts.
const TERRAIN_HOST = preload("res://tests/support/terrain_host.gd")
const V14_CONTRACTS = preload("res://tests/support/terrain_v14_contracts.gd")
var failures: Array[String] = []

func _init() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		push_error("FAIL: " + message)

func run() -> void:
	await _check_pristine_rear_wrecks()
	_check_site_query_boundary()
	_check_worker_height_prefix()
	var world: Node3D = TERRAIN_HOST.new()
	root.add_child(world)
	current_scene = world
	await V14_CONTRACTS.run(self, world, check)
	world.queue_free()
	await process_frame
	if failures.is_empty(): print("PASS: v14 landforms, forest generation and atmosphere satisfy sampled contracts")
	quit(0 if failures.is_empty() else 1)


func _check_site_query_boundary() -> void:
	var forward := WorldField.new(42)
	var reverse := WorldField.new(42)
	var opening := forward.stop(0)
	var radius := 420.0
	var boundary := -float(opening.s) - radius
	var inside := boundary + 0.000001
	var outside := boundary - 0.000001
	var forward_inside := forward.sites_near_z(inside, radius)
	var forward_outside := forward.sites_near_z(outside, radius)
	var reverse_outside := reverse.sites_near_z(outside, radius)
	var reverse_inside := reverse.sites_near_z(inside, radius)
	check(opening in forward_inside and opening not in forward_outside,
		"The site query preserves both sides of a full-precision radius boundary")
	check(forward_inside == reverse_inside and forward_outside == reverse_outside,
		"Querying either side first returns the same sites")


func _check_worker_height_prefix() -> void:
	var field := WorldField.new(42)
	var worker := WorldField.new(42, field.profile)
	var first := field.road_height(12000.0)
	var prefix_size := field.route._height_knots.size()
	worker.merge_surface_plans(field)
	check(worker.route._height_knots.size() == prefix_size and worker.road_height(12000.0) == first,
		"A new worker inherits the completed road elevation prefix")
	var farther := worker.road_height(15000.0)
	check(field.route._height_knots.size() == prefix_size,
		"Extending the worker's elevation prefix leaves the live field's copy intact")
	field.merge_surface_plans(worker)
	check(field.route._height_knots.size() == worker.route._height_knots.size()
		and field.road_height(15000.0) == farther, "The live field takes back the worker's longer prefix")


func _check_pristine_rear_wrecks() -> void:
	var chunk := ChunkGenerator.new()
	var field := WorldField.new(3)
	chunk.field = field
	for band in [-2, -1, 0]: await ForestScenery.prepare(chunk, band, false)
	var pristine := RearWreckLayout.plan(field)
	check(not pristine.placements.is_empty(), "The seed-3 rear layout places wrecks")
	for band in [-2, -1, 0]:
		for index in range(ForestScenery.trees(field, band).size()):
			field.destroyed_trees[TreeImpact.forest_id(Vector2i(0, band), index)] = true
	check(RearWreckLayout.plan(field) == pristine, "Felled trees cannot change the first rear wreck layout")
	chunk.free()
