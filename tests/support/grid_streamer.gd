extends "res://world/world_generator.gd"
## Synthetic load fixture. Only the input plans differ from production streaming.
const SPAWN := Vector3(606, 0, -75)
var empty := false
var fog := false

class TestField extends WorldField:
	var flat := false

	func height_at(x: float, z: float) -> float:
		return 0.0 if flat else 1.2 * sin(x / 45.0) * sin(z / 37.0)

	func surface(x: float, z: float) -> Dictionary:
		return {"height": height_at(x, z), "reserved": false, "occupied": false, "gravel": 0.0,
			"road": {"distance": 80.0, "width": 0.0}, "water_height": -INF, "river_bank": 0.0,
			"track": 1.0, "mix": regions.blend(Vector2(x, z)), "valley": 200.0, "relief": 0.0}

	func sites_near(_point: Vector3, _radius: float) -> Array[Dictionary]:
		return []

	func trees(cell: Vector2i, _grid: TerrainGrid = null) -> Array[Dictionary]:
		if forest_cache.has(cell): return forest_cache[cell]
		var result: Array[Dictionary] = []
		if flat: return result
		var rng := rng_for(cell.y, "grid_trees_%d" % cell.x)
		var length := profile.chunk_length
		for i in 100:
			var x := (cell.x + rng.randf()) * length
			var z := -(cell.y + rng.randf()) * length
			# Open driving lanes through the centres, including the RV start.
			if absf(fposmod(x, length) - length / 2) < 9 or absf(fposmod(-z, length) - length / 2) < 9: continue
			result.append({"point": Vector3(x, height_at(x, z), z), "height": rng.randf_range(10, 17)})
		forest_cache[cell] = result
		if forest_cache.size() > 64: forest_cache.erase(forest_cache.keys()[0])
		return result

class TestChunk extends ChunkGenerator:
	func _seam_trees(neighbour: Vector2i) -> Array[Dictionary]:
		return (field as TestField).trees(neighbour)

	func generate(data: WorldField, _spawner: POISpawner, gradual := false) -> void:
		field = data
		name = "Grid_%d_%d" % [key.x, key.y]
		_slice_start = Time.get_ticks_usec()
		var rect := layout.rect(key, field.profile)
		var ground: Dictionary
		if gradual:
			var sampler := TestField.new(field.world_seed, field.profile)
			sampler.flat = (field as TestField).flat
			ground = await _await_worker(_start_worker(get_tree(), _sample_ground.bind(sampler, rect, sites), "Grid ground"))
		else:
			ground = _sample_ground(field, rect, sites)
		await _build_ground(gradual, ground)
		if not (field as TestField).flat:
			var trees := _seam_trees(key)
			var body := ForestTrunks.new()
			body.name = "ForestTrunks"
			var poses := []
			for i in trees.size():
				var id := TreeImpact.forest_id(key, i)
				if field.destroyed_trees.has(id): continue
				var point: Vector3 = trees[i].point
				var height: float = trees[i].height
				body.add_trunk(point, height, id)
				poses.append(Transform3D(Basis.from_scale(Vector3(3, height, 3)), point))
			body.visuals = ForestScenery.batch(self, "ForestTree0", ForestMeshes.tree(0), poses)
			add_child(body)
			if gradual and slice_exhausted(): await _pause()
			var planned := {}
			var rng := field.rng_for(key.y, "grid_scatter_%d" % key.x)
			for layer in ScatterCatalog.layers():
				planned[layer.id] = []
				if layer.id not in [&"grass", &"boulder", &"tall_grass"]: continue
				var inner := rect.grow(-6)
				for i in (12 if layer.solid else 250):
					var p := inner.position + inner.size * Vector2(rng.randf(), rng.randf())
					var offset := (p - rect.get_center()).abs()
					if layer.solid and minf(offset.x, offset.y) < 10: continue
					if not grid.probe(p.x, p.y): continue
					var pose := Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(p.x, grid.height, p.y))
					planned[layer.id].append({"pose": pose, "variant": i % layer.variants.size()})
			await ScatterScenery.build_placements(self, planned, gradual)
		await _build_navigation(gradual)
		_stabilize_support_names(self)
		_measure_slice()

func _init() -> void:
	profile = WorldProfile.new()
	world_seed = 42

func _create_field() -> WorldField:
	var result := TestField.new(world_seed, profile)
	result.flat = empty
	return result

func _new_chunk() -> ChunkGenerator:
	return TestChunk.new()

func _giant_weather_allows_spawn() -> bool:
	return fog

func _giant_plan_for_key(key: Vector2i) -> Dictionary:
	var segment := Vector2i(99, 99)
	if key != layout.at(SPAWN, profile) or segment in generated_giant_segments: return {}
	return {"segment": segment, "tile": key, "candidates": [Vector3(SPAWN.x, field.height_at(SPAWN.x, SPAWN.z), SPAWN.z)]}

func _valid_giant_point(point: Vector3) -> bool:
	return point.is_finite() and field.normal_at(point.x, point.z).y > 0.95
