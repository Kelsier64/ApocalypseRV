extends RefCounted
class_name ForestScenery
## Deterministic forest cells shared by rendering, collision and seam navigation.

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
	# Mesh kind -> poses and colours. Kinds come from BiomeCatalog.mesh_kind.
	var poses: Dictionary[int, Array] = {}
	var colors: Dictionary[int, Array] = {}
	var body := ForestTrunks.new()
	body.name = "ForestTrunks"
	for i in range(planned.size()):
		var tree: Dictionary = planned[i]
		var tree_id := TreeImpact.forest_id(chunk.key, i)
		if chunk.field.destroyed_trees.has(tree_id): continue
		var kind: int = tree.mesh_kind
		if not poses.has(kind):
			poses[kind] = []
			colors[kind] = []
		poses[kind].append(tree.pose)
		colors[kind].append(tree.color)
		body.add_trunk(tree, tree_id)
		chunk.decoration_positions.append(tree.point)
		if gradual and chunk.slice_exhausted(): await chunk._pause()
	var kinds := poses.keys()
	kinds.sort()
	for kind: int in kinds:
		body.visuals.merge(batch(chunk, "ForestTree%d" % kind, ForestMeshes.tree(kind), poses[kind], body, ForestMeshes.tree(kind, true), colors[kind]))
		if gradual and chunk.slice_exhausted(): await chunk._pause()
	return body

## Optional colours, one per pose, become MultiMesh instance colours.
static func batch(parent: Node3D, title: String, mesh: Mesh, poses: Array, body: ForestTrunks = null, reduced: Mesh = null, colors: Array = []) -> Dictionary:
	var instances := {}
	if poses.is_empty(): return instances
	if body == null or reduced == null: reduced = mesh
	# Cull local cells rather than rendering the whole tile at once.
	var cells: Dictionary = {}
	var tints: Dictionary = {}
	for i in poses.size():
		var pose: Transform3D = poses[i]
		var cell := Vector2i(floori(pose.origin.x / 48.0), floori(pose.origin.z / 48.0))
		if not cells.has(cell):
			cells[cell] = []
			tints[cell] = []
		cells[cell].append(pose)
		if not colors.is_empty(): tints[cell].append(colors[i])
	for cell: Vector2i in cells:
		var origin := Vector3(cell.x * 48.0 + 24, 0, cell.y * 48.0 + 24)
		instances.merge(_cell(parent, title, mesh, cells[cell], origin, cell, body, reduced, tints[cell]))
	return instances

static func _cell(parent: Node3D, title: String, mesh: Mesh, poses: Array, origin: Vector3, cell: Vector2i, body: ForestTrunks, reduced: Mesh, colors: Array = []) -> Dictionary:
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.mesh = mesh
	multi.use_colors = not colors.is_empty()
	multi.instance_count = poses.size()
	var terrain_mist: bool = parent is ChunkGenerator
	# Neither culling nor the distance test may move when the mesh changes.
	var mesh_bounds := mesh.get_aabb().merge(reduced.get_aabb())
	var bounds := AABB()
	for i in range(poses.size()):
		var pose: Transform3D = poses[i]
		pose.origin -= origin
		multi.set_instance_transform(i, pose)
		if multi.use_colors: multi.set_instance_color(i, colors[i])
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
	node.set_meta("forest_kind", title.trim_prefix("ForestTree").trim_prefix("ForestBrush").to_int())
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
