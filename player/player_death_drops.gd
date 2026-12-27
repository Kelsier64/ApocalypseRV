extends RefCounted
## Chooses room for a batch of loose props before the ragdoll starts. The
## reservations also cover props the physics server has yet to publish.
const CLEARANCE := 0.035
const SOLID_LAYER := 1
const RINGS := [0.45, 0.8, 1.15, 1.55]

var _space: PhysicsDirectSpaceState3D
var _anchor: Vector3
var _cabin: Node3D
var _basis: Basis
var _exclude: Array[RID]
var _mask: int
var _has_floor: bool
var _reserved: Array[AABB] = []


func _init(player: CharacterBody3D, anchor: Vector3, cabin: Node3D) -> void:
	_space = player.get_world_3d().direct_space_state
	_anchor = anchor
	_cabin = cabin
	_basis = Basis(Vector3.UP, player.global_rotation.y)
	_exclude = [player.get_rid()]
	_mask = player.collision_mask
	_has_floor = not _floor(anchor).is_empty()


func place(prop: Node3D) -> Transform3D:
	var shapes: Array[CollisionShape3D] = []
	var bounds := AABB()
	var basis := _basis * prop.basis
	for child in prop.get_children():
		if not child is CollisionShape3D or child.disabled or child.shape == null: continue
		var box: AABB = (Transform3D(basis, Vector3.ZERO) * child.transform) * child.shape.get_debug_mesh().get_aabb()
		bounds = box if shapes.is_empty() else bounds.merge(box)
		shapes.append(child)
	# Try low, spread-out spots first, then the body's footprint and nearby air.
	# A barrel uses its full upright collider here, without the manual toss.
	for lift in [0.12, 0.35, 0.65]:
		for radius in RINGS:
			for direction in 12:
				var offset: Vector3 = _basis * (Vector3.FORWARD.rotated(Vector3.UP, TAU * direction / 12.0) * radius)
				var pose := _try_pose(basis, bounds, shapes, _anchor + offset, lift)
				if pose.is_finite(): return pose
		var at_body := _try_pose(basis, bounds, shapes, _anchor, lift)
		if at_body.is_finite(): return at_body

	# Extremely cramped geometry can rule out every ordinary release. Keep
	# the prop at the body and clear of the other backpack items.
	var fallback := _anchor + Vector3.UP * (CLEARANCE - bounds.position.y)
	for box in _reserved:
		if box.intersects(_at(bounds, fallback)):
			fallback.y = box.end.y - bounds.position.y + CLEARANCE * 2.0
	return _reserve(basis, bounds, fallback)


func _try_pose(basis: Basis, bounds: AABB, shapes: Array[CollisionShape3D], at: Vector3, lift: float) -> Transform3D:
	var rejected := Transform3D(basis, Vector3.INF)
	var floor_hit := _floor(at)
	if _has_floor and floor_hit.is_empty(): return rejected
	if not floor_hit.is_empty(): at.y = floor_hit.position.y
	at.y += lift - bounds.position.y
	var box := _at(bounds, at)
	if is_instance_valid(_cabin) and not Chassis.CABIN.grow(CLEARANCE).encloses(_cabin.global_transform.affine_inverse() * box):
		return rejected
	for reserved in _reserved:
		if reserved.intersects(box): return rejected
	var center := box.get_center()
	var from := Vector3(_anchor.x, center.y, _anchor.z)
	if not from.is_equal_approx(center) and not _ray(from, center).is_empty(): return rejected
	var pose := Transform3D(basis, at)
	for shape in shapes:
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = shape.shape
		query.transform = pose * shape.transform
		query.collision_mask = _mask
		query.exclude = _exclude
		query.margin = CLEARANCE
		if not _space.intersect_shape(query, 1).is_empty(): return rejected
	return _reserve(basis, bounds, at)


func _reserve(basis: Basis, bounds: AABB, at: Vector3) -> Transform3D:
	_reserved.append(_at(bounds, at))
	return Transform3D(basis, at)


func _at(bounds: AABB, at: Vector3) -> AABB:
	return AABB(bounds.position + at, bounds.size).grow(CLEARANCE)


func _floor(at: Vector3) -> Dictionary:
	return _ray(at + Vector3.UP * 0.25, at - Vector3.UP * 0.45)


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	return _space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, SOLID_LAYER, _exclude))
