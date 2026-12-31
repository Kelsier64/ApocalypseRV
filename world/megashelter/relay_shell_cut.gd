extends RefCounted
## All coordinates are relative to the centre of the entrance wall. The front
## two metres lie inside the thick facade. Even the shortest annex is 8 m deep.
const INNER := AABB(Vector3(-6.8, -0.2, -7.8), Vector3(13.6, 18.2, 9.5))
const DOOR := AABB(Vector3(-4.54, 0, 1.6), Vector3(1.38, 2.7, 1.8))
const BREACH := AABB(Vector3(-5.5, 13.5, 1.6), Vector3(4.5, 3.25, 2.8))

static func origin(plan: Dictionary) -> Vector3:
	return Vector3(plan.access_point.x, 0, plan.depth * 0.5)


static func openings(plan: Dictionary) -> Array[AABB]:
	var holes: Array[AABB] = [INNER, DOOR]
	if not plan.ruin.is_empty(): holes.append(BREACH)
	for i in holes.size(): holes[i].position += origin(plan)
	return holes


static func bind_shader(material: ShaderMaterial, plan: Dictionary) -> void:
	var holes := openings(plan)
	for i in holes.size():
		material.set_shader_parameter("cut_min%d" % i, holes[i].position)
		material.set_shader_parameter("cut_max%d" % i, holes[i].end)


## Cut each enclosing box into non-overlapping slabs. Even the doorway recess
## can intersect several layers of the facade.
static func carve(box: AABB, holes: Array[AABB]) -> Array[AABB]:
	var parts: Array[AABB] = [box]
	for hole in holes:
		for i in range(parts.size() - 1, -1, -1):
			var middle := parts[i]
			if not middle.intersects(hole): continue
			parts.remove_at(i)
			for axis in 3:
				if middle.position[axis] < hole.position[axis]:
					var low := middle
					low.end[axis] = hole.position[axis]
					if low.size[axis] > 0.001: parts.append(low)
					middle.size[axis] -= low.size[axis]
					middle.position[axis] = hole.position[axis]
				if middle.end[axis] > hole.end[axis]:
					var high := middle
					high.size[axis] = middle.end[axis] - hole.end[axis]
					high.position[axis] = hole.end[axis]
					if high.size[axis] > 0.001: parts.append(high)
					middle.end[axis] = hole.end[axis]
	return parts


## The silo and flak bodies are unions of yawed boxes. Clip each footprint
## against the remaining slabs, keeping the real polygon on the outside.
static func add_turned(host: Node3D, turned: Dictionary, holes: Array[AABB]) -> void:
	var pose: Transform3D = turned.transform
	var half: Vector3 = turned.size * 0.5
	var bounds := pose * AABB(-half, turned.size)
	if not holes.any(func(hole: AABB) -> bool: return bounds.intersects(hole)):
		host._add_solid(pose, turned.size)
		return
	var outline := PackedVector2Array()
	for corner in [Vector2(-1,-1), Vector2(1,-1), Vector2(1,1), Vector2(-1,1)]:
		var p := pose * Vector3(corner.x * half.x, 0, corner.y * half.z)
		outline.append(Vector2(p.x, p.z))
	for part in carve(bounds, holes):
		var a := part.position
		var b := part.end
		var rect := PackedVector2Array([Vector2(a.x,a.z), Vector2(b.x,a.z), Vector2(b.x,b.z), Vector2(a.x,b.z)])
		for polygon in Geometry2D.intersect_polygons(outline, rect):
			var vertices := PackedVector3Array()
			for point in polygon:
				for y: float in [a.y, b.y]: vertices.append(Vector3(point.x, y, point.y))
			var shape := ConvexPolygonShape3D.new()
			shape.points = vertices
			var collider := CollisionShape3D.new()
			collider.shape = shape
			collider.set_meta("navigation_solid", true)
			host.get_node("Collision").add_child(collider)
