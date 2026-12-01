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
	var world: Node3D = TERRAIN_HOST.new()
	root.add_child(world)
	current_scene = world
	await V14_CONTRACTS.run(self, world, check)
	world.queue_free()
	await process_frame
	if failures.is_empty(): print("PASS: v14 landforms, forest generation and atmosphere satisfy sampled contracts")
	quit(0 if failures.is_empty() else 1)
