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
	_check_site_query_boundary()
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
