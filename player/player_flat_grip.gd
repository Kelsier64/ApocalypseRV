extends RefCounted
## An authored item is pinched at one end, lies on the open palm or is held from its
## side. Fit its contacts once in item space so every animation sample uses the same visible surfaces.
var carry_basis: Basis
var palm: Vector3
var wrist: Basis
var radial: Vector3
var tips := {}
var two_finger_pinch := false
## The item-local front: away from an open palm, toward the player in a side grip.
var up := Vector3.UP
## Joint directions in palm space (thumbward, fingerward, out of the palm) for
## an open palm or a side grip. Empty for a pinch, which uses tips.
var cradle := {}
## Palm space to the space of the resting box, which a side grip leans in the hand.
var lean := Transform3D.IDENTITY
var digit_radius := DIGIT_RADIUS

## The glove's palm surface and the front of its cuff, in palm space.
const PALM_HEIGHT := .0145
const CUFF_FRONT := -.018
const DIGIT_RADIUS := .0125
const HAND_LENGTH := .16
const NEIGHBOR_BEND := .12
## A side grip: how the item faces the player in degrees, its lean in the hand in
## radians, and where its near edge and back rest in palm space.
const GRASP_PITCH := 72.0
const GRASP_YAW := 12.0
const GRASP_LEAN := .35
const GRASP_HEIGHT := .0125
const GRASP_BACK := .043
## Fingers closing on a side grip fit tighter than beside an open palm without clipping.
const GRASP_RADIUS := .010

func _init(item: Item, box: AABB, meshes: Array[MeshInstance3D], side: String, joints: Dictionary) -> void:
	# A packet authored standing up shows its front along +Z. Fit it lying on
	# its back with the top edge pointing away, then turn the result to match.
	var turn := Basis.IDENTITY
	if box.size.z < minf(box.size.x, box.size.y): turn = Basis(Vector3.RIGHT, PI * .5)
	var laid := Transform3D(turn.inverse(), Vector3.ZERO)
	if item.grip_style == Item.GripStyle.CRADLE: _fit_cradle(laid * box, side, joints)
	elif item.grip_style == Item.GripStyle.GRASP: _fit_grasp(laid * box, side, joints)
	else: _fit_pinch(item, laid * box, meshes, side, laid)
	up = turn * Vector3.UP
	palm = turn * palm
	wrist = turn * wrist
	radial = turn * radial
	carry_basis *= turn.inverse()
	for digit: String in tips: tips[digit] = turn * tips[digit]
	var marker := item.get_node_or_null("GripRight" if side == "R" else "GripLeft") as Node3D
	if marker != null: palm = item.to_local(marker.global_position)

func _fit_pinch(item: Item, box: AABB, meshes: Array[MeshInstance3D], side: String, laid: Transform3D) -> void:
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
	# Support the near end, leaving the rest of the packet visible.
	var across := -span * .5 + .008
	var along := -length * .5 - .009
	var anchor := middle + radial * across + forward * along
	var triangles := PackedVector3Array()
	for mesh in meshes:
		var relative := item.global_transform.affine_inverse() * mesh.global_transform
		triangles.append_array(laid * relative * mesh.mesh.get_faces())
	var seal := item.get_node_or_null("PinchContact") as Marker3D
	if seal != null:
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
	palm = anchor - Vector3.UP * (box.size.y * .5 + .009)
	var hand_radial := radial * cos(.78) + Vector3.UP * sin(.78)
	wrist = Basis(hand_radial, forward, hand_radial.cross(forward))
	var offsets := {
		"thumb": Vector2(.014, .036),
		"index": Vector2(.012, .065),
		"middle": Vector2(.001, .076),
	}
	for digit: String in offsets:
		var offset: Vector2 = offsets[digit]
		var x := clampf(across + offset.x, -span * .5 + .006, span * .5 - .006)
		var y := clampf(along + offset.y, -length * .5 + .006, length * .5 - .006)
		var outward := Vector3.UP if digit == "thumb" else Vector3.DOWN
		tips[digit] = _face(middle + radial * x + forward * y, outward, box, triangles) + outward * .005

func _fit_cradle(box: AABB, side: String, joints: Dictionary) -> void:
	var handed := 1.0 if side == "R" else -1.0
	# A small box points its long side along the fingers. A case longer than the
	# hand lies across it, so its front faces the player.
	var forward := Vector3.RIGHT if box.size.x > box.size.z and box.size.x < HAND_LENGTH else Vector3.FORWARD
	radial = forward.cross(Vector3.UP) * handed
	wrist = Basis(radial, forward, radial.cross(forward))
	carry_basis = Basis.from_euler(Vector3(deg_to_rad(30), deg_to_rad(8) * handed, 0))
	if forward == Vector3.RIGHT: carry_basis *= Basis(Vector3.UP, PI * .5)
	var span := absf(box.size.dot(radial))
	var length := absf(box.size.dot(forward))
	var edge := span * .5
	var resting := AABB(Vector3(edge - span, CUFF_FRONT, PALM_HEIGHT), Vector3(span, length, box.size.y))
	palm = box.get_center() - radial * (edge - span * .5) - forward * (CUFF_FRONT + length * .5) - Vector3.UP * (PALM_HEIGHT + box.size.y * .5)
	cradle["thumb"] = _rest_thumb(resting, joints["thumb"], Vector2i(-10, 70), Vector2i(10, 70), [])
	_curl_fingers(resting, joints, .45, 1.2)

## Hold an item upright from its side, the way a pack of cards is held: the
## front faces the player under the thumb and the fingers reach around the back.
func _fit_grasp(box: AABB, side: String, joints: Dictionary) -> void:
	var handed := 1.0 if side == "R" else -1.0
	var forward := Vector3.RIGHT if box.size.x > box.size.z and box.size.x < HAND_LENGTH else Vector3.FORWARD
	radial = forward.cross(Vector3.UP) * handed
	carry_basis = Basis.from_euler(Vector3(deg_to_rad(GRASP_PITCH), deg_to_rad(GRASP_YAW) * handed, 0))
	if forward == Vector3.RIGHT: carry_basis *= Basis(Vector3.UP, PI * .5)
	var span := absf(box.size.dot(radial))
	var length := absf(box.size.dot(forward))
	var thick := box.size.y
	var resting := AABB(Vector3(-minf(length * .5 - .004, .062), minf(.008, GRASP_BACK - thick), GRASP_HEIGHT), Vector3(length, thick, span))
	var pivot := Vector3(0, .03, 0)
	var turned := Basis(Vector3.BACK, -GRASP_LEAN)
	digit_radius = GRASP_RADIUS
	lean = Transform3D(turned, pivot - turned * pivot)
	# Palm-space axes seen from the item: up its length, into its back, across it.
	var axes := Basis(forward, Vector3.DOWN, -radial)
	palm = box.get_center() + axes * (lean.origin - resting.get_center())
	var thumbward := axes * (turned * Vector3.RIGHT)
	var fingerward := axes * (turned * Vector3.UP)
	wrist = Basis(thumbward, fingerward, thumbward.cross(fingerward))
	cradle["thumb"] = _rest_thumb(resting, joints["thumb"], Vector2i(20, 90), Vector2i(0, 180), [_direction(65, 90), _direction(75, 60)])
	_curl_fingers(resting, joints, 1.0, 1.5)

## Close the fingers outward from the middle one. A finger beside a narrow item
## follows its neighbor instead of curling up on its own.
func _curl_fingers(box: AABB, joints: Dictionary, most_first: float, most_second: float) -> void:
	var bends := {}
	for digit: String in ["middle", "index", "ring", "pinky"]:
		var limit := Vector2(most_first, most_second)
		if digit != "middle":
			limit = limit.min(bends["ring" if digit == "pinky" else "middle"] + Vector2.ONE * NEIGHBOR_BEND)
		bends[digit] = _curl_finger(box, joints[digit], limit)
		var link: Vector3 = joints[digit][1] - joints[digit][0]
		var flat := Vector3(link.x, link.y, 0).normalized()
		cradle[digit] = [flat * cos(bends[digit].x) + Vector3.BACK * sin(bends[digit].x), flat * cos(bends[digit].x + bends[digit].y) + Vector3.BACK * sin(bends[digit].x + bends[digit].y)]

## Bend one joint at a time until it meets the box. Returns both joint angles.
func _curl_finger(box: AABB, joint: Array, limit: Vector2) -> Vector2:
	var start: Vector3 = joint[0]
	var link: Vector3 = joint[1] - start
	var flat := Vector3(link.x, link.y, 0).normalized()
	var bend := func(angle: float) -> Vector3: return flat * cos(angle) + Vector3.BACK * sin(angle)
	var first := -.35
	while first + .03 <= limit.x and _clearance(box, start, start + bend.call(first + .03) * link.length()) >= 0.0: first += .03
	var knuckle: Vector3 = start + bend.call(first) * link.length()
	var second := -.35
	while second + .03 <= limit.y and _clearance(box, knuckle, knuckle + bend.call(first + second + .03) * link.length()) >= 0.0: second += .03
	return Vector2(first, second)

## Lay the thumb against the near side of the box, as close to rest as possible.
func _rest_thumb(box: AABB, joint: Array, lifts: Vector2i, spreads: Vector2i, wanted: Array) -> Array[Vector3]:
	var start: Vector3 = joint[0]
	var link: Vector3 = joint[1] - start
	var reach := link.length()
	var best := INF
	var result: Array[Vector3] = [link.normalized(), link.normalized()]
	for lift in range(lifts.x, lifts.y + 1, 10):
		for spread in range(spreads.x, spreads.y + 1, 10):
			var first := _direction(lift, spread)
			var knuckle := start + first * reach
			# The first bone starts inside the palm, so judge its outer half.
			if _clearance(box, start + first * reach * .4, knuckle) < 0.0: continue
			for tip_lift in range(maxi(lift - 20, -10), lift + 41, 10):
				for tip_spread in range(spread - 60, spread + 1, 10 if wanted.is_empty() else 15):
					var second := _direction(tip_lift, tip_spread)
					var gap := _clearance(box, knuckle, knuckle + second * reach)
					if gap < 0.0: continue
					var cost := gap * 30.0 + first.angle_to(link if wanted.is_empty() else wanted[0]) * .5 + second.angle_to(first if wanted.is_empty() else wanted[1]) * .25
					if cost >= best: continue
					best = cost
					result = [first, second]
	return result

static func _direction(lift: float, spread: float) -> Vector3:
	var up := deg_to_rad(lift)
	var out := deg_to_rad(spread)
	return Vector3(cos(up) * sin(out), cos(up) * cos(out), sin(up))

func _clearance(box: AABB, from: Vector3, to: Vector3) -> float:
	var nearest := INF
	for sample in 6:
		var point := lean * from.lerp(to, sample / 5.0)
		nearest = minf(nearest, point.distance_to(point.clamp(box.position, box.end)))
	return nearest - digit_radius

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
