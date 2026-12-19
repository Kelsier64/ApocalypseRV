extends RefCounted
class_name ScatterScenery
## Turns ScatterCatalog layers into deterministic placements for one tile, then
## into batched visuals and one compound collider. Every layer owns an RNG stream,
## so adding, removing or retuning a layer never moves another layer's props.
const MASK_CELL := 8.0
const SEAM := 4.0

## Open tiles use only ground layers. Fit a whole number of jitter cells to
## each tile on both axes so every candidate has exactly one owner.
static func plan_tile(field: WorldField, key: Vector2i, grid: TerrainGrid, brush: Array[Transform3D]) -> Dictionary:
	var bounds := field.tiles.rect(key, field.profile)
	var mask := {}
	for tree in field.trees(key, grid): _claim(mask, tree.point.x, tree.point.z, 0.8)
	_plan_brush(field, key, bounds, grid, mask, brush)
	var result := {}
	for layer in ScatterCatalog.layers():
		var placements: Array[Dictionary] = []
		result[layer.id] = placements
		if layer.pattern != ScatterLayer.Pattern.GRID: continue
		var rng := field.regions.rng(key, "scatter_" + String(layer.id))
		var count := ceili(bounds.size.x / layer.spacing)
		var step := bounds.size.x / count
		for row in count:
			for column in count:
				var p := bounds.position + Vector2(column + rng.randf_range(0.08, 0.92), row + rng.randf_range(0.08, 0.92)) * step
				_consider(field, layer, rng, mask, grid, p.x, p.y, placements, bounds)
	_root_drifts(field, key, grid, result[&"sand_mound"])
	return result

## Reuse the mound batches. The drift remains when its tree is knocked
## down, like the rest of the soil. It never claims collision or an ID.
static func _root_drifts(field: WorldField, key: Vector2i, grid: TerrainGrid, placements: Array) -> void:
	for tree in field.trees(key, grid):
		var point: Vector3 = tree.point
		var p := Vector2(point.x, point.z)
		var biome := field.biome_at(p)
		if biome.scatter(&"sand_mound") <= 0.0: continue
		var sand := field.soil_at(p, biome).soil[EnvironmentField.Soil.SAND]
		if tree.health == TreeSpecies.Health.LIVING or sand < 0.5 or not grid.probe(p.x, p.y) or grid.normal.y < 0.86: continue
		# Meet the protruding trunk even when its foot is buried and tilted.
		var up: Vector3 = tree.pose.basis.y.normalized()
		point += up * (tree.bury / up.y)
		if not grid.probe(point.x, point.z) or grid.wet or grid.reserved: continue
		point.y = grid.height
		var wind := Vector3(0.83, 0, 0.56).slide(grid.normal).normalized()
		var basis := Basis(wind, grid.normal, wind.cross(grid.normal))
		var size := clampf(tree.radius * 2.5, 0.42, 0.9) * sand
		var pose := Transform3D(basis.scaled_local(Vector3(size, size, size * 0.65)), point + wind * size * 0.35)
		placements.append({"pose": pose, "variant": 0, "root": true})

## A 12 by 12 lattice leaves room in the shrub ledger. Reject wet and
## protected cells before fitting other scatters around the woody stems.
static func _plan_brush(field: WorldField, key: Vector2i, bounds: Rect2, grid: TerrainGrid,
		mask: Dictionary, brush: Array[Transform3D]) -> void:
	var rng := field.regions.rng(key, "understory")
	const SIDE := 12
	var step := bounds.size.x / SIDE
	for row in SIDE:
		for col in SIDE:
			var p := bounds.position + Vector2(col + rng.randf_range(0.14, 0.86), row + rng.randf_range(0.14, 0.86)) * step
			# Draw every value of the cell before any rejection.
			var roll := rng.randf()
			var size := Vector3(rng.randf_range(3.0, 4.7), rng.randf_range(3.3, 4.8), rng.randf_range(2.6, 4.4))
			var yaw := rng.randf_range(-PI, PI)
			if not grid.probe(p.x, p.y) or grid.reserved or grid.wet or grid.normal.y < 0.82: continue
			var cover := field.stands.understory(p)
			var density := field.biomes.at(p).amount(&"understory")
			var bank := smoothstep(0.05, 0.55, grid.bank)
			var chance := maxf(density * lerpf(0.12, 1.0, cover), minf(1.0, bank * lerpf(0.35, 1.3, cover)))
			if roll >= chance * field.profile.decoration_density or _blocked(mask, p.x, p.y, 0.95): continue
			_claim(mask, p.x, p.y, 0.95)
			var basis := Basis(Vector3.UP, yaw).scaled_local(size)
			brush.append(Transform3D(basis, Vector3(p.x, grid.height, p.y)))

static func build_placements(chunk: ChunkGenerator, planned: Dictionary, gradual: bool) -> void:
	var body := StaticBody3D.new()
	body.name = "ScatterSolids"
	var shapes := {}
	var total := 0
	for layer in ScatterCatalog.layers():
		var placements: Array = planned[layer.id]
		total += placements.size()
		for variant in range(layer.variants.size()):
			var id := layer.variants[variant]
			var poses: Array = []
			for placement: Dictionary in placements:
				if int(placement.variant) != variant: continue
				poses.append(placement.pose)
				if not layer.solid: continue
				if not shapes.has(id):
					var box := BoxShape3D.new()
					box.size = ScatterMeshes.solid(id).size
					shapes[id] = box
				var shape := CollisionShape3D.new()
				shape.shape = shapes[id]
				var pose: Transform3D = placement.pose
				shape.transform = pose.translated_local(ScatterMeshes.solid(id).get_center())
				body.add_child(shape)
			var instances := ForestScenery.batch(chunk, "Scatter_%s_%d" % [layer.id, variant], ScatterMeshes.mesh(id), poses)
			if not layer.shadows:
				var seen := {}
				for entry: Dictionary in instances.values():
					if seen.has(entry.node): continue
					seen[entry.node] = true
					entry.node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if gradual and chunk.slice_exhausted(): await chunk._pause()
	chunk.add_child(body)
	print("SCATTER tile=%s placements=%d solids=%d" % [chunk.key, total, body.get_child_count()])

static func _consider(field: WorldField, layer: ScatterLayer, layer_rng: RandomNumberGenerator, mask: Dictionary, grid: TerrainGrid, x: float, z: float, placements: Array[Dictionary], tile := Rect2()) -> void:
	# One draw per candidate from the layer stream. Whatever an earlier layer
	# claimed, a rejection here cannot shift the samples of later candidates.
	var rng := RandomNumberGenerator.new()
	rng.seed = layer_rng.randi()
	var roll := rng.randf()
	var chance := layer.density * field.profile.decoration_density
	var moisture := 0.0
	if roll >= chance * (1.0 + layer.steep_bonus): return
	var biome := field.biomes.at(Vector2(x, z))
	if layer.bank_min <= 0.0: chance *= biome.scatter(layer.id)
	if chance <= 0.0: return
	if layer.id in [&"grass", &"tall_grass", &"fern", &"reed", &"dry_tuft", &"sand_mound", &"scree"]:
		var soil := field.soil_at(Vector2(x, z), biome)
		var sand := soil.soil[EnvironmentField.Soil.SAND]
		var gravel := soil.soil[EnvironmentField.Soil.GRAVEL]
		moisture = lerpf(biome.amount(&"moisture"), soil.humidity, 0.25)
		match layer.id:
			&"dry_tuft", &"sand_mound": chance *= smoothstep(0.12, 0.7, sand)
			&"scree": chance *= lerpf(0.55, 1.0, smoothstep(0.0, 0.25, gravel))
			_: chance *= (1.0 - smoothstep(0.12, 0.55, sand + gravel + soil.soil[EnvironmentField.Soil.ASH]))
	if layer.cluster > 0.0:
		var noise := field.clusters.get_noise_2d(x + layer.cluster_offset.x, z + layer.cluster_offset.y)
		chance *= lerpf(1.0, clampf((noise + 0.30) * 1.8, 0.0, 1.0), layer.cluster)
	if roll >= chance * (1.0 + layer.steep_bonus): return
	if not grid.probe(x, z) or grid.wet: return
	# Verge layers grow right up to the asphalt, inside the carriageway margin
	# that every other layer treats as reserved.
	if grid.occupied if layer.road_min < 4.0 else grid.reserved: return
	var size := rng.randf_range(layer.scale_min, layer.scale_max)
	var footprint := layer.radius * size
	if grid.edge < layer.road_min + footprint or grid.edge > layer.road_max + 1.0: return
	if grid.bank < layer.bank_min or grid.normal.y < layer.normal_min: return
	if moisture < layer.moisture_min: return
	if layer.steep_bonus > 0.0 and rng.randf() * (1.0 + layer.steep_bonus) > 1.0 + layer.steep_bonus * smoothstep(0.03, 0.22, 1.0 - grid.normal.y): return
	if layer.solid:
		# Solid props stay inside their own tile and clear of roads and sites.
		if not tile.grow(-footprint - SEAM).has_point(Vector2(x, z)): return
		if field.regions.plan(field.regions.at(Vector2(x, z))).clearance(Vector2(x, z)) < footprint + 5.0: return
		for site in field.locations.touching(field.tiles.at(Vector3(x, 0, z), field.profile)):
			if site.distance_to(Vector2(x, z)) < footprint + SitePlan.FLAT: return
	if footprint > 0.0:
		if _blocked(mask, x, z, footprint): return
		_claim(mask, x, z, footprint)
	placements.append({"pose": _pose(layer, rng, Vector3(x, grid.height, z), grid.normal, size), "variant": rng.randi_range(0, layer.variants.size() - 1)})

static func _pose(layer: ScatterLayer, rng: RandomNumberGenerator, point: Vector3, normal: Vector3, size: float) -> Transform3D:
	var up := Vector3.UP.lerp(normal, layer.align).normalized()
	var right := up.cross(Vector3.FORWARD).normalized()
	var basis := Basis(right, up, right.cross(up)).rotated(up, rng.randf_range(-PI, PI))
	if layer.tilt > 0.0:
		var axis := Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1))
		if axis.length() > 0.01: basis = basis.rotated(axis.normalized(), rng.randf_range(0.0, layer.tilt))
	var stretch := Vector3(size, size * rng.randf_range(layer.height_scale.x, layer.height_scale.y), size)
	return Transform3D(basis.scaled_local(stretch), point - up * layer.sink * size)

static func _claim(mask: Dictionary, x: float, z: float, radius: float) -> void:
	for cx in range(floori((x - radius) / MASK_CELL), floori((x + radius) / MASK_CELL) + 1):
		for cz in range(floori((z - radius) / MASK_CELL), floori((z + radius) / MASK_CELL) + 1):
			var key := Vector2i(cx, cz)
			if not mask.has(key): mask[key] = []
			mask[key].append(Vector3(x, z, radius))

static func _blocked(mask: Dictionary, x: float, z: float, radius: float) -> bool:
	for cx in range(floori((x - radius) / MASK_CELL), floori((x + radius) / MASK_CELL) + 1):
		for cz in range(floori((z - radius) / MASK_CELL), floori((z + radius) / MASK_CELL) + 1):
			for other: Vector3 in mask.get(Vector2i(cx, cz), []):
				if Vector2(x - other.x, z - other.y).length() < radius + other.z: return true
	return false
