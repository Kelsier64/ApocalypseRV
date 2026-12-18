extends RefCounted
class_name ForestScenery
## Deterministic forest cells shared by rendering, collision and seam navigation.

static func trees(field: WorldField, band: int) -> Array[Dictionary]:
	return field.forest_cache.get(band, [] as Array[Dictionary])

static func planned_trees(field: WorldField, band: int) -> Array[Dictionary]:
	if not field.forest_cache.has(band): _prepare_v14(field, band)
	return trees(field, band)

static func prepare(chunk: ChunkGenerator, band: int, gradual: bool) -> void:
	if chunk.field.forest_cache.has(band): return
	await _prepare_v14(chunk.field, band, chunk if gradual else null)

static func build(chunk: ChunkGenerator, gradual: bool) -> void:
	await _build_v14(chunk, gradual)

static func _prepare_v14(field: WorldField, band: int, slice_host: ChunkGenerator = null) -> void:
	var result: Array[Dictionary] = []
	var rng := field.rng_for(band, "flora_v14_trees", 14)
	for row in range(19):
		for column in range(112):
			# Query the same float32 coordinates ultimately stored by Node3D.
			var horizontal := Vector2(-444.0 + column * 8.0 + rng.randf_range(-3.4, 3.4), -band * 150.0 - (row + 0.5) * 150.0 / 19.0 + rng.randf_range(-2.5, 2.5))
			var x := horizontal.x
			var z := horizontal.y
			var weights := field.landforms.flora_weights(x, z)
			if rng.randf() > weights.x * field.profile.decoration_density: continue
			var sample := field.surface(x, z)
			if sample.reserved or sample.road.distance < sample.road.width * 0.5 + 7.5 or is_finite(float(sample.water_height)): continue
			var normal := field.normal_at(x, z)
			if normal.y < cos(deg_to_rad(40.0)): continue
			var point := Vector3(x, sample.height, z)
			var mesh_kind := field.landforms.tree_choice(x, z, rng.randf())
			var appearance: Vector3 = sample.appearance
			var ridge := lerpf(1.0 if int(appearance.x) == 3 else 0.0, 1.0 if int(appearance.y) == 3 else 0.0, appearance.z)
			result.append({"point": point, "normal": normal, "height": rng.randf_range(lerpf(11.0, 7.5, ridge), lerpf(19.0, 13.0, ridge)), "width": rng.randf_range(2.8, 4.2), "angle": rng.randf_range(-PI, PI), "kind": mesh_kind % 3, "mesh_kind": mesh_kind})
			if slice_host != null and slice_host.slice_exhausted(): await slice_host._pause()
		if slice_host != null and slice_host.slice_exhausted(): await slice_host._pause()
	field.forest_cache[band] = result
	if field.forest_cache.size() > 16: field.forest_cache.erase(field.forest_cache.keys()[0])

static func _build_v14(chunk: ChunkGenerator, gradual: bool) -> void:
	await TreeFall.prepare(chunk)
	if not is_instance_valid(chunk) or not chunk.is_inside_tree(): return
	for band in [chunk.band, chunk.band - 1, chunk.band + 1]: await prepare(chunk, band, gradual)
	var planned := trees(chunk.field, chunk.band)
	var body := await _trunks(chunk, planned, gradual)
	var shrubs: Array = [[], [], [], [], []]
	# Grass, reeds, scree and ferns are ScatterCatalog layers. Only the roadside
	# screens stay here: their woody shrubs are destructible and carry saved IDs.
	# Keep the foreground layered: tall trunks alone expose the whole valley.
	var shrub_body := _brush_body()
	var shrub_shape := _brush_shape()
	var screens := chunk.field.rng_for(chunk.band, "flora_v14_shelter", 14)
	for row in range(TreeImpact.SHRUB_ROWS):
		if gradual and chunk.slice_exhausted(): await chunk._pause()
		var s := chunk.band * 150.0 + (row + 0.5) * 150.0 / TreeImpact.SHRUB_ROWS
		var frame := chunk.field.road_frame(s)
		var half := chunk.field.road_width(s) * 0.5
		for side: float in [-1.0, 1.0]:
			for column in range(3):
				var point := frame * Vector3(side * (half + 9.0 + column * 9.0 + screens.randf_range(-2.0, 2.0)), 0, screens.randf_range(-2.1, 2.1))
				var weights := chunk.field.landforms.flora_weights(point.x, point.z)
				if screens.randf() > clampf(weights.y * 1.5, 0.12, 0.92) * chunk.field.profile.decoration_density: continue
				var sample := chunk.field.surface(point.x, point.z)
				if sample.reserved or sample.road.distance < sample.road.width * 0.5 + 5.5 or is_finite(float(sample.water_height)): continue
				if chunk.field.normal_at(point.x, point.z).y < 0.72: continue
				point.y = sample.height
				var wet := screens.randf() < smoothstep(0.65, 0.85, weights.z) or float(sample.river_bank) > 0.45
				var kind := 1 if wet else FloraMeshes.WOODY_SHRUB
				var size := Vector3(screens.randf_range(2.0, 3.5), screens.randf_range(2.4, 4.0), screens.randf_range(1.7, 2.8))
				if wet: size = Vector3(screens.randf_range(1.3, 2.1), screens.randf_range(1.15, 1.65), screens.randf_range(1.3, 2.1))
				var pose := Transform3D(Basis(Vector3.UP, screens.randf_range(-PI, PI)).scaled(size), point)
				if not wet:
					var index := row * 6 + (0 if side < 0.0 else 3) + column
					if not _add_brush(chunk, shrub_body, shrub_shape, pose, index): continue
				shrubs[kind].append(pose)
	for kind in range(5):
		var instances := batch(chunk, "ForestBrush%d" % kind, FloraMeshes.ground(kind), shrubs[kind], shrub_body, FloraMeshes.ground(kind, true))
		if kind == FloraMeshes.WOODY_SHRUB: shrub_body.visuals = instances
		if gradual and chunk.slice_exhausted(): await chunk._pause()
	chunk.add_child(body)
	chunk.add_child(shrub_body)
	print("FOREST v14 band=%d trees=%d screens=%d" % [chunk.band, planned.size(), shrubs[1].size() + shrubs[4].size()])

static func _brush_body() -> ForestTrunks:
	var body := ForestTrunks.new()
	body.name = "ForestShrubs"
	body.is_shrub = true
	body.collision_layer = TreeImpact.SHRUB_LAYER
	body.collision_mask = 0
	return body

static func _brush_shape() -> BoxShape3D:
	var box := BoxShape3D.new()
	box.size = Vector3(0.48, 0.64, 0.48)
	return box

static func _add_brush(chunk: ChunkGenerator, body: ForestTrunks, box: BoxShape3D, pose: Transform3D, index: int) -> bool:
	var key := TreeImpact.shrub_id(chunk.key, index)
	if chunk.field.destroyed_trees.has(key): return false
	var shape := CollisionShape3D.new()
	shape.shape = box
	shape.transform = pose.translated_local(Vector3.UP * box.size.y * 0.5)
	shape.set_meta("tree_id", key)
	shape.set_meta("tree_point", pose.origin)
	body.add_child(shape)
	return true

static func build_brush(chunk: ChunkGenerator, planned: Array[Transform3D], gradual: bool) -> void:
	if planned.is_empty(): return
	var body := _brush_body()
	var box := _brush_shape()
	var poses: Array[Transform3D] = []
	for i in planned.size():
		if _add_brush(chunk, body, box, planned[i], i): poses.append(planned[i])
		if gradual and chunk.slice_exhausted(): await chunk._pause()
	var kind := FloraMeshes.WOODY_SHRUB
	body.visuals = batch(chunk, "ForestBrush%d" % kind, FloraMeshes.ground(kind), poses, body, FloraMeshes.ground(kind, true))
	chunk.add_child(body)

static func build_trees(chunk: ChunkGenerator, planned: Array[Dictionary], gradual: bool) -> void:
	await TreeFall.prepare(chunk)
	if not is_instance_valid(chunk) or not chunk.is_inside_tree(): return
	var body := await _trunks(chunk, planned, gradual)
	chunk.add_child(body)

static func _trunks(chunk: ChunkGenerator, planned: Array[Dictionary], gradual: bool) -> ForestTrunks:
	var tree_poses: Array = [[], [], [], [], [], [], [], []]
	var body := ForestTrunks.new()
	body.name = "ForestTrunks"
	for i in range(planned.size()):
		var tree: Dictionary = planned[i]
		var tree_id := TreeImpact.forest_id(chunk.key, i)
		if chunk.field.destroyed_trees.has(tree_id): continue
		var kind: int = tree.mesh_kind
		tree_poses[kind].append(Transform3D(Basis(Vector3.UP, tree.angle).scaled(Vector3(tree.width, tree.height, tree.width)), tree.point))
		body.add_trunk(tree.point, tree.height, tree_id)
		chunk.decoration_positions.append(tree.point)
		if gradual and chunk.slice_exhausted(): await chunk._pause()
	for kind in range(8):
		body.visuals.merge(batch(chunk, "ForestTree%d" % kind, ForestMeshes.tree(kind), tree_poses[kind], body, ForestMeshes.tree(kind, true)))
		if gradual and chunk.slice_exhausted(): await chunk._pause()
	return body

static func batch(parent: Node3D, title: String, mesh: Mesh, poses: Array, body: ForestTrunks = null, reduced: Mesh = null) -> Dictionary:
	var instances := {}
	if poses.is_empty(): return instances
	if body == null or reduced == null: reduced = mesh
	# Cull local cells rather than rendering the entire 900 m band at once.
	var cells: Dictionary = {}
	for pose: Transform3D in poses:
		var cell := Vector2i(floori(pose.origin.x / 48.0), floori(pose.origin.z / 48.0))
		if not cells.has(cell): cells[cell] = []
		cells[cell].append(pose)
	for cell: Vector2i in cells:
		var origin := Vector3(cell.x * 48.0 + 24, 0, cell.y * 48.0 + 24)
		instances.merge(_cell(parent, title, mesh, cells[cell], origin, cell, body, reduced))
	return instances

static func _cell(parent: Node3D, title: String, mesh: Mesh, poses: Array, origin: Vector3, cell: Vector2i, body: ForestTrunks, reduced: Mesh) -> Dictionary:
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.mesh = mesh
	multi.instance_count = poses.size()
	var terrain_mist: bool = parent is ChunkGenerator
	# Neither culling nor the distance test may move when the mesh changes.
	var mesh_bounds := mesh.get_aabb().merge(reduced.get_aabb())
	var bounds := AABB()
	for i in range(poses.size()):
		var pose: Transform3D = poses[i]
		pose.origin -= origin
		multi.set_instance_transform(i, pose)
		if terrain_mist or mesh != reduced:
			var instance_bounds := pose * mesh_bounds
			bounds = instance_bounds if i == 0 else bounds.merge(instance_bounds)
	if terrain_mist or mesh != reduced: multi.custom_aabb = bounds
	if mesh != reduced:
		multi.set_meta("full_detail", mesh)
		body.track_detail(multi, origin + bounds.get_center(), reduced)
	var node := MultiMeshInstance3D.new()
	node.name = "%s_%d_%d" % [title, cell.x, cell.y]
	node.position = origin
	node.set_meta("forest_kind", title.right(1).to_int())
	node.multimesh = multi
	if title.begins_with("ForestBrush"):
		# Trunks, canopy and terrain provide the large shadows; small undergrowth
		# still receives them without resubmitting every twig to the shadow pass.
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Hysteresis suppresses toggling; disappearance is hidden by distant fog.
	node.visibility_range_end = 160 if title.begins_with("ForestBrush") else 340
	node.visibility_range_end_margin = 16
	if terrain_mist:
		# Visibility ranges use the batch AABB center, not its nearest leaf.
		# Include its full radius and both hysteresis directions so the entire
		# cell is concealed before the renderer switches it on or off.
		var radius := bounds.size.length() * 0.5
		var atmosphere := _atmosphere(parent)
		node.visibility_range_end = maxf(node.visibility_range_end, atmosphere.landscape_end + radius + node.visibility_range_end_margin + atmosphere.cull_buffer)
	parent.add_child(node)
	var instances := {}
	for i in range(poses.size()):
		var pose: Transform3D = poses[i]
		pose.origin -= origin
		instances[poses[i].origin] = {"node": node, "index": i, "pose": pose}
	return instances

static func _atmosphere(node: Node) -> WorldAtmosphereProfile:
	while node != null:
		var clock := node.get_node_or_null("WorldClock") as WorldClock
		if clock != null: return clock.atmosphere
		node = node.get_parent()
	return preload("res://world/world_atmosphere_profile.tres")
