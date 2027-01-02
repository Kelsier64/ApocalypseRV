extends RefCounted
class_name StationShellCut
## Hollows a relay station's shell where its rooms are: the same boxes cut the
## meshes, in station_shell_cut.gdshaderinc, and the colliders.
const MOST := 32 ## Boxes the shader takes.

## The first `torn` holes are rooms a break runs through.
## `rounded` holds 1 for every one that is the square around a round room.
static func bind(material: ShaderMaterial, holes: Array[AABB], torn := 0, rounded := PackedInt32Array()) -> void:
	var low := PackedVector3Array()
	var high := PackedVector3Array()
	for hole in holes.slice(0, MOST):
		low.append(hole.position)
		high.append(hole.end)
	low.resize(MOST)
	high.resize(MOST)
	material.set_shader_parameter("cut_count", mini(holes.size(), MOST))
	rounded.resize(MOST)
	material.set_shader_parameter("cut_round", rounded)
	material.set_shader_parameter("cut_torn", torn)
	material.set_shader_parameter("cut_low", low)
	material.set_shader_parameter("cut_high", high)

## The parts of a box outside every hole, as boxes that do not overlap.
static func carve(box: AABB, holes: Array[AABB]) -> Array[AABB]:
	var parts: Array[AABB] = [box]
	for hole in holes:
		if not box.intersects(hole): continue
		for index in range(parts.size() - 1, -1, -1):
			var middle := parts[index]
			if not middle.intersects(hole): continue
			parts.remove_at(index)
			for axis: int in [1, 0, 2]: # Level slabs first: navigation reads the pieces.
				var low := middle
				low.size[axis] = clampf(hole.position[axis] - middle.position[axis], 0.0, middle.size[axis])
				if low.size[axis] > 0.001: parts.append(low)
				var high := middle
				high.position[axis] = clampf(hole.end[axis], middle.position[axis], middle.end[axis])
				high.size[axis] = middle.end[axis] - high.position[axis]
				if high.size[axis] > 0.001: parts.append(high)
				var end := high.position[axis]
				middle.position[axis] += low.size[axis]
				middle.size[axis] = end - middle.position[axis]
	return parts

## A box turned about the upright axis keeps its slanted faces: each remaining
## slab is clipped to its footprint. Points come in pairs, bottom and top.
static func carve_turned(turned: Dictionary, holes: Array[AABB]) -> Array[PackedVector3Array]:
	var pose: Transform3D = turned.transform
	var half: Vector3 = turned.size * 0.5
	var bounds := pose * AABB(-half, turned.size)
	var outline := PackedVector2Array()
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var p := pose * Vector3(corner.x * half.x, 0, corner.y * half.z)
		outline.append(Vector2(p.x, p.z))
	return carve_outline(outline, bounds.position.y, bounds.end.y, holes)

## The parts of an upright body outside every hole.
static func carve_outline(outline: PackedVector2Array, low: float, high: float, holes: Array[AABB]) -> Array[PackedVector3Array]:
	var bounds := AABB(Vector3(outline[0].x, low, outline[0].y), Vector3(0, high - low, 0))
	for point in outline: bounds = bounds.expand(Vector3(point.x, low, point.y))
	var result: Array[PackedVector3Array] = []
	for part in carve(bounds, holes):
		var a := part.position
		var b := part.end
		for polygon in Geometry2D.intersect_polygons(outline, PackedVector2Array([Vector2(a.x, a.z), Vector2(b.x, a.z), Vector2(b.x, b.z), Vector2(a.x, b.z)])):
			var points := PackedVector3Array()
			for point in polygon:
				for y: float in [a.y, b.y]: points.append(Vector3(point.x, y, point.y))
			result.append(points)
	return result
