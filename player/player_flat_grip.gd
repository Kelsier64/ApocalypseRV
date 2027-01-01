extends RefCounted
## An authored packet rests label-up on the fingertips or palm. Fit its contacts
## once in item space so every animation sample uses the same visible surfaces.
var carry_basis: Basis
var palm: Vector3
var wrist: Basis
var radial: Vector3
var tips := {}
var two_finger_pinch := false

func _init(item: Item, box: AABB, meshes: Array[MeshInstance3D], side: String) -> void:
	_fit(item, box, meshes, side)
	var marker := item.get_node_or_null("GripRight" if side == "R" else "GripLeft") as Node3D
	if marker != null: palm = item.to_local(marker.global_position)

func _fit(item: Item, box: AABB, meshes: Array[MeshInstance3D], side: String) -> void:
	var pinch := item.grip_style == Item.GripStyle.PINCH
	var handed := 1.0 if side == "R" else -1.0
	var forward := Vector3.RIGHT if box.size.x > box.size.z else Vector3.FORWARD
	# Angle the broad face into view and keep the long dimension above the grip.
	carry_basis = Basis.from_euler(Vector3(deg_to_rad(48), deg_to_rad(-12) * handed, deg_to_rad(-5) * handed))
	var align_length := Basis(Vector3.UP, PI * .5) if forward == Vector3.RIGHT else Basis.IDENTITY
	carry_basis *= align_length
	radial = forward.cross(Vector3.UP) * handed
	var span := absf(box.size.dot(radial))
	var length := absf(box.size.dot(forward))
	var middle := box.get_center()
	# Support the near end, leaving the rest of the wrapper or pouch visible.
	var across := -span * .5 + .008 if pinch else span * .5 - minf(span * .48, .033)
	var along := -length * .5 + (-.009 if pinch else .043)
	var anchor := middle + radial * across + forward * along
	var triangles := PackedVector3Array()
	for mesh in meshes:
		var relative := item.global_transform.affine_inverse() * mesh.global_transform
		triangles.append_array(relative * mesh.mesh.get_faces())
	var seal := item.get_node_or_null("PinchContact") as Marker3D
	if pinch and seal != null:
		two_finger_pinch = true
		# Both fingertips oppose at one spot on the clear seal. Leave room for
		# the bent index behind the foil and the other fingers below its edge.
		var point := item.to_local(seal.global_position)
		if side == "L": point -= radial * (2.0 * (point - middle).dot(radial))
		palm = point - forward * .050 - radial * .018 - Vector3.UP * .027
		var knuckles := radial * cos(.55) + Vector3.UP * sin(.55)
		wrist = Basis(knuckles, forward, knuckles.cross(forward))
		carry_basis = Basis(Vector3.UP, .30 * handed) * Basis(Vector3.RIGHT, .94) * align_length
		tips["thumb"] = _face(point, Vector3.UP, box, triangles) + Vector3.UP * .005
		# The index pad meets the foil on the radial side of its end bone.
		var index_center := point - radial * .005 - forward * .002
		tips["index"] = _face(index_center, Vector3.DOWN, box, triangles) + Vector3.DOWN * .003
		return
	if pinch:
		palm = anchor - Vector3.UP * (box.size.y * .5 + .009)
	else:
		palm = _face(anchor, Vector3.DOWN, box, triangles) - Vector3.UP * .002
	var tilt := .78 if pinch else .28
	var hand_radial := radial * cos(tilt) + Vector3.UP * sin(tilt)
	wrist = Basis(hand_radial, forward, hand_radial.cross(forward))
	var offsets := {
		"thumb": Vector2(.014, .036 if pinch else .045),
		"index": Vector2(.012, .065),
		"middle": Vector2(.001 if pinch else -.004, .076),
	}
	if not pinch:
		offsets["ring"] = Vector2(-.024, .077)
		offsets["pinky"] = Vector2(-.041, .063)
	for digit: String in offsets:
		var offset: Vector2 = offsets[digit]
		var x := clampf(across + offset.x, -span * .5 + .006, span * .5 - .006)
		var y := clampf(along + offset.y, -length * .5 + .006, length * .5 - .006)
		var outward := Vector3.UP if digit == "thumb" else Vector3.DOWN
		# Reaching over a thick box tilts the thumb, which lowers its broad pad.
		var skin := .005 + (.003 * smoothstep(.025, .045, box.size.y) if pinch and digit == "thumb" else 0.0)
		tips[digit] = _face(middle + radial * x + forward * y, outward, box, triangles) + outward * skin

func _face(seed: Vector3, outward: Vector3, box: AABB, triangles: PackedVector3Array) -> Vector3:
	var origin := seed + outward * (box.size.y + .05)
	var nearest := INF
	var contact := seed
	for i in range(0, triangles.size(), 3):
		var point: Variant = Geometry3D.ray_intersects_triangle(origin, -outward, triangles[i], triangles[i + 1], triangles[i + 2])
		if point is Vector3:
			var distance := origin.distance_squared_to(point)
			if distance < nearest:
				nearest = distance
				contact = point
	return contact
