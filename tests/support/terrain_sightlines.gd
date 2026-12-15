extends RefCounted
## Offline geometry check. Sample the horizontal view through the windshield
## without the cab, fog, HUD or other actors. Use the actual rendered triangles,
## including crowns that trunk physics deliberately omits.
const RAYS := 121
const HALF_ANGLE := PI / 6.0

static func measure(stream: OpenWorldGenerator, eye: Transform3D) -> Dictionary:
	var distances: Array[float] = []
	var ends := PackedVector3Array()
	var start := eye.origin
	var forward := (-eye.basis.z).slide(Vector3.UP).normalized()
	for i in RAYS:
		var angle := lerpf(-HALF_ANGLE, HALF_ANGLE, float(i) / (RAYS - 1))
		ends.append(start + forward.rotated(Vector3.UP, angle) * stream.visibility)
		distances.append(stream.visibility)
	var triangles := {}
	var textures := {}
	for entry in stream.active_chunks:
		var ground: MeshInstance3D = entry.node.get_node("Ground")
		_trace(ground.mesh.generate_triangle_mesh(), ground.global_transform, ground.get_aabb(), start, ends, distances)
		for node in entry.node.get_children():
			if not node is MultiMeshInstance3D or not node.name.begins_with("Forest"): continue
			var batch := node as MultiMeshInstance3D
			var multi := batch.multimesh
			var box := batch.global_transform * multi.custom_aabb
			if box.position.y > start.y or box.end.y < start.y: continue
			if not triangles.has(multi.mesh):
				triangles[multi.mesh] = _surfaces(multi.mesh, textures)
			for i in multi.instance_count:
				var pose := batch.global_transform * multi.get_instance_transform(i)
				if pose.basis.determinant() == 0.0: continue
				for surface: Dictionary in triangles[multi.mesh]:
					_trace(surface.mesh, pose, multi.mesh.get_aabb(), start, ends, distances, surface)
	distances.sort()
	return {"median_m": distances[RAYS >> 1], "p90_m": distances[roundi(0.9 * (RAYS - 1))],
		"clear": distances.count(stream.visibility), "rays": RAYS}

# Evaluate the cutout at the hit UV. Mip filtering, screen pixels and the
# driver's interior mask remain visual checks. Ground still uses its fast path.
static func _surfaces(mesh: Mesh, textures: Dictionary) -> Array[Dictionary]:
	var surfaces: Array[Dictionary] = []
	for i in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(i)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var faces := TriangleMesh.new()
		var surface := {"mesh": faces}
		var mat := mesh.surface_get_material(i) as ShaderMaterial
		if mat != null and mat.get_meta("forest_foliage", false):
			var texture: Texture2D = mat.get_shader_parameter("surface_texture")
			if not textures.has(texture): textures[texture] = texture.get_image()
			surface.image = textures[texture]
			surface.cutout = mat.get_shader_parameter("cutout")
			surface.uv = arrays[Mesh.ARRAY_TEX_UV]
			surface.vertices = verts
		# Forest surface tools emit unindexed triangles in UV order.
		faces.create_from_faces(verts)
		surfaces.append(surface)
	return surfaces

static func _transparent(surface: Dictionary, hit: Dictionary) -> bool:
	var index := int(hit.face_index) * 3
	var vertices: PackedVector3Array = surface.vertices
	var uv: PackedVector2Array = surface.uv
	var weights := Geometry3D.get_triangle_barycentric_coords(hit.position, vertices[index], vertices[index + 1], vertices[index + 2])
	var at := uv[index] * weights.x + uv[index + 1] * weights.y + uv[index + 2] * weights.z
	var image: Image = surface.image
	var pixel := Vector2i(at * Vector2(image.get_size())).clamp(Vector2i.ZERO, image.get_size() - Vector2i.ONE)
	return image.get_pixelv(pixel).a < surface.cutout

static func _trace(mesh: TriangleMesh, pose: Transform3D, bounds: AABB, eye: Vector3,
		ends: PackedVector3Array, distances: Array[float], surface := {}) -> void:
	var box := pose * bounds
	if eye.y < box.position.y or eye.y > box.end.y: return
	var inverse := pose.affine_inverse()
	var local_eye := inverse * eye
	for i in RAYS:
		if box.intersects_segment(eye, ends[i]) == null: continue
		var target := inverse * ends[i]
		var origin := local_eye
		var hit := mesh.intersect_segment(origin, target)
		while not hit.is_empty():
			var distance := eye.distance_to(pose * hit.position)
			if distance >= distances[i]: break
			if not surface.has("image") or not _transparent(surface, hit):
				distances[i] = distance
				break
			origin = hit.position + local_eye.direction_to(target) * 0.0001
			if (target - origin).dot(target - local_eye) <= 0.0: break
			hit = mesh.intersect_segment(origin, target)
