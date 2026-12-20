extends SceneTree
## Headless uncapped frame time from a real seam trunk impact through both tiles' republication.
const WAIT := preload("res://tests/support/test_wait.gd")
const GENERATOR := preload("res://world/world_generator.gd")
const FINGERPRINT := preload("res://tests/support/chunk_fingerprint.gd")

func _init() -> void:
	run.call_deferred()

func run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	var generator := GENERATOR.new()
	generator.world_seed = 42
	generator.restore_keys.assign([Vector2i(0, 0), Vector2i(0, 1)])
	generator.restoring_entities = true
	world.add_child(generator)
	if not await WAIT.generator_idle(self, generator):
		_fail("initial navigation did not publish")
		return
	var chunks: Array[ChunkGenerator] = []
	for entry in generator.active_chunks: chunks.append(entry.node)
	if chunks.size() != 2:
		_fail("expected two tiles on the seam")
		return
	# Either tile can own a trunk baked into both navigation sources.
	chunks.sort_custom(func(a: ChunkGenerator, b: ChunkGenerator) -> bool: return a.key.y < b.key.y)
	var verify := "--verify" in OS.get_cmdline_user_args()
	var source_sizes: Array[int] = []
	if verify:
		for chunk in chunks: source_sizes.append(chunk._navigation_source.get_indices().size())
	var body: ForestTrunks
	var shape_index := -1
	for i in chunks.size():
		body = chunks[i].get_node("ForestTrunks") as ForestTrunks
		for owner_id: int in body.get_shape_owners():
			var shape := body.shape_owner_get_owner(owner_id) as CollisionShape3D
			if not chunks[1 - i]._tree_index_starts.has(shape.get_meta("tree_id")): continue
			shape_index = body.shape_owner_get_shape_index(owner_id, 0)
			break
		if shape_index >= 0: break
	if shape_index < 0:
		_fail("seed 42 has no seam trunk")
		return
	await process_frame
	var start := Time.get_ticks_usec()
	var last := start
	if not body.vehicle_tree_impact(shape_index, Vector3.FORWARD):
		_fail("the seam trunk rejected the impact")
		return
	var peak := 0.0
	var rebuilding := [false, false]
	while Time.get_ticks_usec() - start < 60000000:
		await process_frame
		var now := Time.get_ticks_usec()
		peak = maxf(peak, (now - last) / 1000.0)
		last = now
		for i in range(chunks.size()):
			rebuilding[i] = rebuilding[i] or not chunks[i].navigation_ready
		if rebuilding.all(func(seen: bool) -> bool: return seen) and chunks.all(func(chunk: ChunkGenerator) -> bool: return chunk.navigation_ready):
			print("TREE_BENCH peak_frame_ms=%.2f navigation_ready_ms=%.2f" % [peak, (now - start) / 1000.0])
			if verify and not await _verify_rebuild(chunks, source_sizes): return
			world.queue_free()
			await process_frame
			quit()
			return
	_fail("both tiles did not rebuild and republish")

func _verify_rebuild(chunks: Array[ChunkGenerator], source_sizes: Array[int]) -> bool:
	var fingerprints: Array[Array] = []
	for i in range(chunks.size()):
		var chunk := chunks[i]
		if source_sizes[i] - chunk._navigation_source.get_indices().size() != ChunkGenerator.TREE_INDEX_COUNT:
			_fail("tile %s did not remove exactly one tree box from its source" % chunk.key)
			return false
		fingerprints.append(_navigation_fingerprints(chunk))
		chunk.request_navigation_rebuild()
		chunk._rebuild_navigation()
	if not await WAIT.navigation_ready(self, chunks):
		_fail("full rebuild did not publish")
		return false
	for i in range(chunks.size()):
		if fingerprints[i] != _navigation_fingerprints(chunks[i]):
			_fail("tile %s cached rebuild differs from a fresh parse" % chunks[i].key)
			return false
	print("PASS: both cached tree rebuilds match fresh regular and giant navigation geometry")
	return true

func _navigation_fingerprints(chunk: ChunkGenerator) -> Array[String]:
	return [FINGERPRINT.navigation(chunk.navigation), FINGERPRINT.navigation(chunk.giant_navigation)]

func _fail(reason: String) -> void:
	push_error("Tree benchmark: " + reason)
	quit(1)
