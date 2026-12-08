extends RefCounted
## One connected body yields locally at the teeth. No pre-separated flying cells.
const INTAKE_SHADER = preload("res://equipment/scrapper_intake.gdshader")
const GRIP_HEIGHT := .87
var originals: Array[GeometryInstance3D] = []
var meshes: Array[MeshInstance3D] = []
var surfaces: Array[ShaderMaterial] = []
var rest_bounds := AABB()
var body_pose := Transform3D.IDENTITY
var progress := 0.0
var grip := 0.0
var tooth_phase := 0.0
var flexibility := 0.0
var pivot := Vector3.ZERO
var lean_axis := Vector3.FORWARD

func setup(prop: Node3D, owner: Node3D, bounds: AABB, pose: Transform3D) -> void:
	rest_bounds = pose * bounds
	pivot = Vector3(rest_bounds.get_center().x,rest_bounds.position.y,rest_bounds.get_center().z)
	lean_axis = Vector3.RIGHT if rest_bounds.size.z > rest_bounds.size.x else Vector3.FORWARD
	flexibility = 1.0 if prop.scene_file_path == "res://props/wheel.tscn" else 0.0
	if DisplayServer.get_name() == "headless": return
	for source: MeshInstance3D in prop.find_children("*","MeshInstance3D",true,false):
		if source.mesh == null or not source.is_visible_in_tree(): continue
		var frame := owner.global_transform.affine_inverse()*source.global_transform
		# Share the already-rendered mesh. Rebuilding its triangles at the
		# moment of capture can stall the physics and render frames.
		var visual := MeshInstance3D.new()
		visual.name = "CrushingSurface"
		visual.mesh = source.mesh
		visual.transform = frame
		visual.cast_shadow = source.cast_shadow
		for surface in source.mesh.get_surface_count():
			var material := _material(source.get_active_material(surface))
			material.set_shader_parameter("mesh_to_feed", frame)
			material.set_shader_parameter("feed_to_mesh", frame.affine_inverse())
			visual.set_surface_override_material(surface, material)
			surfaces.append(material)
		owner.add_child(visual)
		meshes.append(visual)
		originals.append(source)
	for original in originals: original.hide()

func _material(base: Material) -> ShaderMaterial:
	var result := ShaderMaterial.new()
	result.shader = INTAKE_SHADER
	if base is StandardMaterial3D:
		result.set_shader_parameter("tint",base.albedo_color)
		result.set_shader_parameter("surface_roughness",base.roughness)
		result.set_shader_parameter("surface_metallic",base.metallic)
		result.set_shader_parameter("uv_scale",base.uv1_scale)
		result.set_shader_parameter("uv_offset",base.uv1_offset)
		if base.albedo_texture != null: result.set_shader_parameter("base_texture",base.albedo_texture)
		if base.normal_enabled and base.normal_texture != null:
			result.set_shader_parameter("has_normal_texture",true)
			result.set_shader_parameter("normal_texture",base.normal_texture)
			result.set_shader_parameter("normal_strength",base.normal_scale)
	result.set_shader_parameter("flexibility",flexibility)
	return result

func advance(amount: float) -> void:
	progress = clampf(amount,0,1)
	var cycle := progress * 7.0
	# The teeth vary the pull while the descent keeps moving.
	var draw := progress - sin(cycle * TAU) * .22 / (7.0 * TAU)
	var approach := maxf(0.0, rest_bounds.position.y - GRIP_HEIGHT)
	var descent := approach * smoothstep(0.0, .45, progress) + (rest_bounds.size.y + .20) * draw
	var load := sin(progress * PI) * smoothstep(0.0, .2, progress)
	var lean := (.08*draw+.32*load+sin(cycle*TAU)*.025*load)*(1.0-flexibility*.4)
	var basis := Basis(lean_axis,lean)*Basis(Vector3.UP,sin(cycle*PI)*.018*load)
	var origin := pivot-basis*pivot-Vector3(0,descent,0)
	origin.x -= pivot.x*smoothstep(0,.45,progress)
	origin.z += (clampf(pivot.z, -.16, .16) - pivot.z) * smoothstep(0.0, .45, progress)
	body_pose = Transform3D(basis,origin)
	var current_bounds := body_pose * rest_bounds
	grip = smoothstep(0.0, .10, progress) * smoothstep(0.0, .055, GRIP_HEIGHT - current_bounds.position.y)
	tooth_phase = cycle * TAU
	# Include the swept surface in the CPU culling bounds.
	current_bounds = current_bounds.merge(AABB(Vector3(-.5,.4,-.5),Vector3(1,1,1))).grow(.08)
	for mesh in meshes:
		mesh.custom_aabb = mesh.transform.affine_inverse() * current_bounds
	for material in surfaces:
		material.set_shader_parameter("body_pose",body_pose)
		material.set_shader_parameter("grip",grip)
		material.set_shader_parameter("tooth_phase",tooth_phase)

func dispose() -> void:
	for mesh in meshes:
		if is_instance_valid(mesh): mesh.queue_free()
	meshes.clear()
	surfaces.clear()
	for original in originals:
		if is_instance_valid(original): original.show()
	originals.clear()
