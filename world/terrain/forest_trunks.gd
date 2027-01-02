extends StaticBody3D
class_name ForestTrunks
## Compound bodies keep dense forest physics cheap; shape owners identify plants.
var is_shrub := false
var visuals: Dictionary = {}
var broken: Dictionary = {}
var _trunk_shape: BoxShape3D

# One decision per species batch, never one process callback per plant.
const DETAIL_DISTANCE := 82.0
const DETAIL_MARGIN := 6.0

class DetailCell:
	var batch: MultiMesh
	var center: Vector3
	var full: Mesh
	var reduced: Mesh

var _cells: Array[DetailCell] = []
var _last_eye := Vector3.INF

func _ready() -> void:
	if not Coop.guest(): return
	var chunk := get_parent() as ChunkGenerator
	if chunk == null: return
	var changes := OutdoorChanges.at(chunk)
	if changes == null: return
	changes.tree_felled.connect(_fell_replica)
	# A fall can arrive while this body's meshes are being assembled over several frames.
	for child in get_children():
		var id: String = child.get_meta("tree_id", "")
		if chunk.field.destroyed_trees.has(id): _hide_tree(child)

func _fell_replica(id: String, direction: Vector3, vehicle_position: Vector3) -> void:
	var chunk := get_parent() as ChunkGenerator
	var prefix := "shrub" if is_shrub else "forest"
	if not id.begins_with("%s:%d:%d:" % [prefix, chunk.key.x, chunk.key.y]): return
	for shape: CollisionShape3D in get_children():
		if shape.get_meta("tree_id", "") != id or shape.disabled or broken.has(shape): continue
		broken[shape] = true
		_break_tree.call_deferred(shape, direction, vehicle_position)
		return

func track_detail(batch: MultiMesh, center: Vector3, reduced: Mesh) -> void:
	var cell := DetailCell.new()
	cell.batch = batch
	cell.center = center
	cell.full = batch.mesh
	cell.reduced = reduced
	_cells.append(cell)
	_last_eye = Vector3.INF

func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null or _cells.is_empty(): return
	update_detail(to_local(camera.get_camera_transform().origin))

func update_detail(eye: Vector3) -> void:
	if eye.distance_squared_to(_last_eye) < 1.0: return
	var initial := not _last_eye.is_finite()
	_last_eye = eye
	for cell in _cells:
		var full := cell.batch.mesh == cell.full
		var threshold := DETAIL_DISTANCE
		if not initial: threshold += DETAIL_MARGIN if full else -DETAIL_MARGIN
		var near_camera := eye.distance_squared_to(cell.center) <= threshold * threshold
		if full != near_camera:
			# Retain all instance transforms, including zero-scale broken trees.
			cell.batch.mesh = cell.full if near_camera else cell.reduced

## One collision box per tree, from the shared trunk record (ForestStands.make):
## a unit box scaled to the bole's real thickness and tilted with the tree.
func add_trunk(tree: Dictionary, tree_id := "") -> void:
	if _trunk_shape == null:
		_trunk_shape = BoxShape3D.new()
		_trunk_shape.size = Vector3.ONE
	var shape := CollisionShape3D.new()
	shape.shape = _trunk_shape
	shape.transform = tree.trunk
	shape.set_meta("tree_point", tree.point)
	shape.set_meta("trunk_radius", tree.radius)
	shape.set_meta("bury", tree.get("bury", 0.0))
	if not tree_id.is_empty(): shape.set_meta("tree_id", tree_id)
	add_child(shape)

func vehicle_tree_is_broken(shape_index: int) -> bool:
	var shape := shape_owner_get_owner(shape_find_owner(shape_index)) as CollisionShape3D
	return shape != null and (shape.disabled or broken.has(shape))

func vehicle_tree_impact(shape_index: int, direction: Vector3, vehicle_position: Vector3 = Vector3.INF) -> bool:
	if Coop.guest(): return false
	var shape := shape_owner_get_owner(shape_find_owner(shape_index)) as CollisionShape3D
	if shape == null or shape.disabled or broken.has(shape): return false
	broken[shape] = true
	var chunk := get_parent() as ChunkGenerator
	if chunk != null:
		var key: String = shape.get_meta("tree_id")
		chunk.field.destroyed_trees[key] = true
		if Coop.hosting():
			var changes := OutdoorChanges.at(chunk)
			if changes != null: Coop.tell(changes, &"fell_tree", [key, direction, vehicle_position])
	_break_tree.call_deferred(shape, direction, vehicle_position)
	return true

func _break_tree(shape: CollisionShape3D, direction: Vector3, vehicle_position: Vector3) -> void:
	if not is_instance_valid(shape) or not is_inside_tree(): return
	var point: Vector3 = shape.get_meta("tree_point")
	var entry: Dictionary = visuals[point]
	var batch_node: MultiMeshInstance3D = entry.node
	var pose: Transform3D = entry.pose
	var fallen := MeshInstance3D.new()
	var multi := batch_node.multimesh
	fallen.mesh = multi.get_meta("full_detail", multi.mesh)
	if multi.use_colors: fallen.set_meta("instance_tint", multi.get_instance_color(entry.index))
	if shape.has_meta("trunk_radius"): fallen.set_meta("trunk_radius", shape.get_meta("trunk_radius"))
	fallen.set_meta("bury", shape.get_meta("bury", 0.0))
	get_parent().add_child(fallen)
	fallen.global_transform = batch_node.global_transform * pose
	_hide_tree(shape)
	TreeFall.spawn(fallen, direction, vehicle_position, is_shrub)
	var chunk := get_parent() as ChunkGenerator
	if chunk != null and not is_shrub: TreeImpact.navigation_changed(chunk, to_global(point), shape.get_meta("tree_id", ""))

func _hide_tree(shape: CollisionShape3D) -> void:
	shape.disabled = true
	var entry: Dictionary = visuals[shape.get_meta("tree_point")]
	# Only the hit instance disappears; its neighbours retain their transforms.
	entry.node.multimesh.set_instance_transform(entry.index, Transform3D(Basis.from_scale(Vector3.ZERO), entry.pose.origin))
