extends RefCounted
## Horizontal cross-sections in station space. Cast through each mesh separately
## so overlapping parts are unioned and through-holes retain their boundaries.
const CELL := 0.025

var meshes: Array[Dictionary] = []
var origin: Vector2
var cell: Vector2
var size: Vector2i

func _init(preview: Node3D, bounds: AABB) -> void:
	var low := Vector2(bounds.position.x, bounds.position.z)
	var high := Vector2(bounds.end.x, bounds.end.z)
	var extent := high - low
	if extent.x <= 0 or extent.y <= 0: return
	var resolution := minf(CELL, extent[extent.min_axis_index()] / 6.0)
	size = Vector2i((extent / maxf(resolution, .003)).ceil())
	cell = extent / Vector2(size)
	origin = low - cell
	size += Vector2i(2, 2) # Empty border identifies the exterior of the inverse mask.
	for instance: MeshInstance3D in preview.get_children():
		var mesh := instance.mesh
		var surfaces := []
		for i in mesh.get_surface_count():
			var primitive := Mesh.PRIMITIVE_TRIANGLES
			if mesh is ArrayMesh: primitive = mesh.surface_get_primitive_type(i)
			if primitive not in [Mesh.PRIMITIVE_TRIANGLES, Mesh.PRIMITIVE_TRIANGLE_STRIP]: continue
			var data := mesh.surface_get_arrays(i)
			surfaces.append([data[Mesh.ARRAY_VERTEX], data[Mesh.ARRAY_INDEX], primitive])
		meshes.append({"surfaces": surfaces, "pose": instance.transform, "box": instance.transform * mesh.get_aabb()})

## The worker owns its acceleration structures and never reads scene nodes or
## mutates shared Mesh resources. Godot returns copy-on-write vertex/index arrays.
func prepare() -> void:
	for part in meshes:
		var faces := PackedVector3Array()
		for surface: Array in part.surfaces:
			var vertices: PackedVector3Array = part.pose * surface[0]
			var indices: PackedInt32Array = surface[1] if surface[1] != null else PackedInt32Array()
			var ordered := vertices
			if not indices.is_empty():
				ordered = PackedVector3Array()
				ordered.resize(indices.size())
				for i in indices.size(): ordered[i] = vertices[indices[i]]
			if surface[2] == Mesh.PRIMITIVE_TRIANGLES:
				faces.append_array(ordered)
			else:
				for i in range(2, ordered.size()):
					faces.append(ordered[i - 2])
					faces.append(ordered[i - 1])
					faces.append(ordered[i])
		part.bvh = TriangleMesh.new()
		if not faces.is_empty(): part.bvh.create_from_faces(faces)
		part.erase("surfaces")

func contours(height: float) -> Array[PackedVector2Array]:
	var loops: Array[PackedVector2Array] = []
	if meshes.is_empty(): return loops
	var solid := BitMap.new()
	var empty := BitMap.new()
	solid.create(size)
	empty.create(size)
	var rect := Rect2i(Vector2i.ZERO, size)
	empty.set_bit_rect(rect, true)
	for part in meshes:
		var box: AABB = part.box
		if height < box.position.y or height > box.end.y: continue
		var first := maxi(1, ceili((box.position.z - origin.y) / cell.y - .5))
		var last := mini(size.y - 2, floori((box.end.z - origin.y) / cell.y - .5))
		for row in range(first, last + 1):
			var z := origin.y + (row + .5) * cell.y
			var x := box.position.x - .001
			var end := Vector3(box.end.x + .001, height, z)
			var start_x := 0.0
			var inside := false
			while x < box.end.x + .001:
				var hit: Dictionary = part.bvh.intersect_segment(Vector3(x, height, z), end)
				if hit.is_empty(): break
				var point: Vector3 = hit.position
				if inside:
					var left := maxi(1, ceili((start_x - origin.x) / cell.x - .5))
					var right := mini(size.x - 2, floori((point.x - origin.x) / cell.x - .5))
					if right >= left:
						var run := Rect2i(left, row, right - left + 1, 1)
						solid.set_bit_rect(run, true)
						empty.set_bit_rect(run, false)
				start_x = point.x
				inside = not inside
				x = maxf(x, point.x) + .00001
	for mask in [solid, empty]:
		for polygon: PackedVector2Array in mask.opaque_to_polygons(rect, 1.0):
			if mask == empty and Geometry2D.is_point_in_polygon(Vector2(.5, .5), polygon): continue
			for i in polygon.size():
				polygon[i] = origin + polygon[i] * cell
			loops.append(polygon)
	return loops
