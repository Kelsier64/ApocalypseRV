extends RefCounted
class_name RoadSpawns
## Pure deterministic road encounters. No loaded-node queries or global RNG.
const WRECK_SCENE := "res://world/starting_shelter/reused_wreck.tscn"
const BARREL_MAN_SCENE := "res://enemies/barrel_man.tscn"
const OIL_BARREL_SCENE := "res://props/oil_barrel.tscn"
const BARREL_CHANCE := 0.20
const BARREL_MAN_CHANCE := 0.08
const STRIP_CHANCE := 0.15
const SAFE_DISTANCE := 450.0
const SEAM_MARGIN := 5.0
# Includes wheels, bumpers and the authored model's intrinsic +0.2 rad yaw.
const WRECK_SIZE := Vector3(4.0, 2.3, 5.3)
const WRECK_BOUNDS := AABB(Vector3(-2.0, -0.1, -2.4), WRECK_SIZE)
const WRECK_MODEL_YAW := 0.2

static func _wreck_count(roll: float) -> int:
	if roll < 0.60: return 0
	if roll < 0.85: return 1
	if roll < 0.95: return 2
	if roll < 0.99: return 3
	return 4

static func _wreck_bounds(pose: Transform3D) -> AABB:
	return (pose * Transform3D(Basis(Vector3.UP, WRECK_MODEL_YAW), Vector3.ZERO)) * WRECK_BOUNDS

static func _wreck_footprint(pose: Transform3D) -> PackedVector2Array:
	var points := PackedVector2Array()
	var aligned := pose * Transform3D(Basis(Vector3.UP, WRECK_MODEL_YAW), Vector3.ZERO)
	for corner in [Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(1, 0, 1), Vector3(-1, 0, 1)]:
		var point: Vector3 = aligned * (corner * WRECK_SIZE * 0.5 + Vector3(0, 0, WRECK_BOUNDS.get_center().z))
		points.append(Vector2(point.x, point.z))
	return points

static func _footprints_overlap(a: PackedVector2Array, b: PackedVector2Array) -> bool:
	# SAT keeps transverse rows separate even on a curving road; their world
	# AABBs overlap although their actual model footprints do not.
	for polygon in [a, b]:
		for index in range(polygon.size()):
			var edge: Vector2 = polygon[(index + 1) % polygon.size()] - polygon[index]
			var axis := Vector2(-edge.y, edge.x).normalized()
			var a_min := INF
			var a_max := -INF
			var b_min := INF
			var b_max := -INF
			for point in a:
				a_min = minf(a_min, point.dot(axis))
				a_max = maxf(a_max, point.dot(axis))
			for point in b:
				b_min = minf(b_min, point.dot(axis))
				b_max = maxf(b_max, point.dot(axis))
			if a_max <= b_min or b_max <= a_min: return false
	return true

static func _flat_intersects(a: AABB, b: AABB, margin := 0.0) -> bool:
	return a.position.x - margin < b.end.x and a.end.x + margin > b.position.x and a.position.z - margin < b.end.z and a.end.z + margin > b.position.z

static func _corners(box: AABB) -> Array[Vector3]:
	return [box.position, Vector3(box.end.x, box.position.y, box.position.z), box.end, Vector3(box.position.x, box.end.y, box.end.z), box.get_center()]

static func build_static(chunk: Node3D, data: Dictionary) -> void:
	for placement in data.wrecks:
		var wreck: Node3D = load(placement.scene).instantiate()
		wreck.name = "RoadWreck"
		chunk.add_child(wreck)
		wreck.global_transform = placement.transform
	for placement in data.strips:
		var strip := TireSpikeStrip.new()
		strip.name = "RoadSpikeStrip"
		chunk.add_child(strip)
		strip.global_transform = placement.transform
