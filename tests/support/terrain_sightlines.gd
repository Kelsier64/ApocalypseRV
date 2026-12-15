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
	for entry in stream.active_chunks:
		var ground: MeshInstance3D = entry.node.get_node("Ground")
		_trace(ground.mesh.generate_triangle_mesh(), ground.global_transform, ground.get_aabb(), start, ends, distances)
		for node in entry.node.get_children():
			if not node is MultiMeshInstance3D or not node.name.begins_with("Forest"): continue
			var batch := node as MultiMeshInstance3D
			var multi := batch.multimesh
			var box := batch.global_transform * multi.custom_aabb
			if box.position.y > start.y or box.end.y < start.y: continue
			if not triangles.has(multi.mesh): triangles[multi.mesh] = multi.mesh.generate_triangle_mesh()
			for i in multi.instance_count:
				var pose := batch.global_transform * multi.get_instance_transform(i)
				if pose.basis.determinant() == 0.0: continue
				_trace(triangles[multi.mesh], pose, multi.mesh.get_aabb(), start, ends, distances)
	distances.sort()
	return {"median_m": distances[RAYS >> 1], "p90_m": distances[roundi(0.9 * (RAYS - 1))],
		"clear": distances.count(stream.visibility), "rays": RAYS}

static func _trace(mesh: TriangleMesh, pose: Transform3D, bounds: AABB, eye: Vector3,
		ends: PackedVector3Array, distances: Array[float]) -> void:
	var box := pose * bounds
	if eye.y < box.position.y or eye.y > box.end.y: return
	var inverse := pose.affine_inverse()
	var local_eye := inverse * eye
	for i in RAYS:
		if box.intersects_segment(eye, ends[i]) == null: continue
		var hit := mesh.intersect_segment(local_eye, inverse * ends[i])
		if not hit.is_empty():
			distances[i] = minf(distances[i], eye.distance_to(pose * hit.position))
