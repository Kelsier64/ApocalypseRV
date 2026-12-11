extends Node3D
class_name CraftingPrintVisual
## Mesh-only presentation; the workstation queue owns time and the real output.
const PRINT_SHADER = preload("res://equipment/crafting_print.gdshader")
const PrintPath = preload("res://equipment/fabricator_path.gd")
var progress: float = 0.0
var preview: Node3D
var _job_id: String = ""
var _materials: Array[ShaderMaterial] = []
var _bounds := AABB()
var _path: PrintPath
var _elapsed := -1.0

static func output_lift(item: Node3D) -> float:
	var bottom := 0.0
	for collider in item.get_children():
		if collider is CollisionShape3D and collider.shape:
			var bounds: AABB = collider.transform * collider.shape.get_debug_mesh().get_aabb()
			bottom = minf(bottom, bounds.position.y)
	return -bottom + 0.06

func sync_job(job: Dictionary, marker_transform: Transform3D) -> void:
	if get_parent() is Item and get_parent().presentation_only: return
	if job.is_empty():
		clear()
		return
	var recipe := RecipeCatalog.find(job.recipe)
	if recipe == null:
		clear()
		return
	if _job_id != str(job.id):
		clear()
		_job_id = str(job.id)
		_build_preview(recipe.scene_path, marker_transform, bool(job.get("crouching", false)), int(job.get("print_orientation", 0)), int(job.get("print_offset", 0)))
		if preview: _path = PrintPath.new(preview, _bounds, recipe.duration, $"../Details".parked_tip())
	progress = clampf(1.0 - float(job.remaining) / maxf(recipe.duration, 0.001), 0.0, 1.0)
	var elapsed := progress * recipe.duration
	var tip := _path.sample(elapsed) if _path else Vector3.INF
	var height := reveal_height(_bounds, progress, tip.y)
	for material in _materials:
		material.set_shader_parameter("progress", progress)
		material.set_shader_parameter("cutoff", height)
	if _path and elapsed != _elapsed:
		var seeking := _elapsed < 0 or elapsed < _elapsed or elapsed - _elapsed > 2.0 * get_physics_process_delta_time()
		$"../Details".set_print_pose(tip, seeking)
		_elapsed = elapsed
		if progress >= 1: $"../Details".park()

## Linear in progress, but never above the nozzle tip: material cannot appear
## where the nozzle has not been. Complete jobs show the whole product.
static func reveal_height(bounds: AABB, progress: float, tip_y: float) -> float:
	var linear := lerpf(bounds.position.y, bounds.end.y + 0.001, progress)
	if progress >= 1.0: return linear
	return minf(linear, maxf(tip_y, bounds.position.y))

func clear() -> void:
	if is_instance_valid(preview):
		remove_child(preview)
		preview.queue_free()
	preview = null
	_materials.clear()
	_job_id = ""
	if _path: _path.finish_build()
	_path = null
	_elapsed = -1.0
	progress = 0.0
	var rig := get_node_or_null("../Details")
	if rig: rig.park()

func _exit_tree() -> void:
	if _path: _path.finish_build()

func _build_preview(scene_path: String, marker_transform: Transform3D, crouching: bool = false, orientation: int = 0, offset_index: int = 0) -> void:
	var source := (load(scene_path) as PackedScene).instantiate() as Node3D
	if source == null: return
	if source is PrintedPlayerBody: source.set_crouching(crouching)
	preview = Node3D.new()
	preview.name = "ProductPreview"
	add_child(preview)
	var output := CraftingOutputPlacement.output_pose(source, marker_transform, orientation, offset_index)
	_copy_meshes(source, output, true)
	source.queue_free()
	var first := true
	for mesh: MeshInstance3D in preview.get_children():
		var bounds: AABB = mesh.transform * mesh.mesh.get_aabb()
		_bounds = bounds if first else _bounds.merge(bounds)
		first = false

func _copy_meshes(node: Node, parent_transform: Transform3D, root_node: bool = false) -> void:
	var local := parent_transform
	if node is Node3D:
		if not node.visible: return
		if not root_node: local *= node.transform
	if node is MeshInstance3D and node.mesh:
		var copy := MeshInstance3D.new()
		copy.mesh = node.mesh
		copy.transform = local
		preview.add_child(copy)
		for surface in node.mesh.get_surface_count():
			var material := ShaderMaterial.new()
			material.shader = PRINT_SHADER
			material.set_shader_parameter("mesh_to_print", local)
			var original: Material = node.get_active_material(surface)
			if original is BaseMaterial3D:
				material.set_shader_parameter("base_color", original.albedo_color)
				material.set_shader_parameter("surface_metallic", original.metallic)
				material.set_shader_parameter("surface_roughness", original.roughness)
				if original.albedo_texture:
					material.set_shader_parameter("has_texture", true)
					material.set_shader_parameter("base_texture", original.albedo_texture)
				material.set_shader_parameter("uv_scale", original.uv1_scale)
				material.set_shader_parameter("uv_offset", original.uv1_offset)
			copy.set_surface_override_material(surface, material)
			_materials.append(material)
	for child in node.get_children():
		_copy_meshes(child, local)
