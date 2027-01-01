extends RefCounted
class_name RoadSpawns
## Pure deterministic road encounters. No loaded-node queries or global RNG.
const BARREL_MAN_SCENE := "res://enemies/barrel_man.tscn"
const OIL_BARREL_SCENE := "res://props/oil_barrel.tscn"
## Any barrel, real or Barrel Man, at every difficulty. `Difficulty.barrel_man_share` decides which.
const BARREL_CHANCE := 0.20
## Share of those barrels on the carriageway. The rest stand on the shoulder.
const BARREL_ON_ROAD_SHARE := 0.20
## How far a shoulder barrel strays from the middle of the shoulder.
const BARREL_SHOULDER_JITTER := 0.4
const STRIP_CHANCE := 0.15
const SAFE_DISTANCE := 450.0
const SEAM_MARGIN := 5.0
# Room a lone wreck needs on the carriageway, larger than the model. Changing it moves wrecks on existing seeds.
const WRECK_SIZE := Vector3(4.0, 2.3, 5.3)
const WRECK_BOUNDS := AABB(Vector3(-2.0, -0.1, -2.4), WRECK_SIZE)

static func _wreck_count(roll: float) -> int:
	if roll < 0.60: return 0
	if roll < 0.85: return 1
	if roll < 0.95: return 2
	if roll < 0.99: return 3
	return 4

static func _wreck_footprint(pose: Transform3D) -> PackedVector2Array:
	var points := PackedVector2Array()
	for corner in [Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(1, 0, 1), Vector3(-1, 0, 1)]:
		var point: Vector3 = pose * (corner * WRECK_SIZE * 0.5 + Vector3(0, 0, WRECK_BOUNDS.get_center().z))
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
	var field: WorldField = chunk.get("field")
	for placement: Dictionary in data.wrecks:
		if field != null and _kept_clear(field, placement): continue
		var wreck := RoadWreck.create(placement, field)
		chunk.add_child(wreck, true)
		wreck.settle(placement.transform)
	for spill: Dictionary in data.get("spills", []): RoadBlockades.build_spill(chunk, spill)
	for placement in data.strips:
		var strip := TireSpikeStrip.new()
		strip.name = "RoadSpikeStrip"
		chunk.add_child(strip)
		strip.global_transform = placement.transform

## A restored RV may stand where its driver had pushed this wreck away.
static func _kept_clear(field: WorldField, placement: Dictionary) -> bool:
	var pose: Transform3D = field.moved_wrecks.get(placement.id, placement.transform)
	for box: Array in field.kept_clear:
		var reach: Vector3 = box[1]
		var bounds := (box[0] as Transform3D).affine_inverse() * pose * AABB(Vector3(-1.3, 0, -2.4), Vector3(2.6, 2.0, 4.8))
		if bounds.intersects(AABB(-reach, reach * 2.0)): return true
	return false
