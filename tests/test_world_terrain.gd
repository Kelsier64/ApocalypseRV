extends SceneTree
## Sampled terrain determinism, white mist, forest culling and atmosphere contracts.
const TERRAIN_HOST = preload("res://tests/support/terrain_host.gd")
const MIST_CONTRACTS = preload("res://tests/support/terrain_mist_contracts.gd")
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
	await MIST_CONTRACTS.run(world, check)
	world.queue_free()
	await process_frame
	if failures.is_empty(): print("PASS: terrain determinism, white mist, forest culling and atmosphere satisfy sampled contracts")
	quit(0 if failures.is_empty() else 1)
