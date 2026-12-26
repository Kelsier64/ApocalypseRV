class_name RVWindowHand
extends RefCounted
## The player model's own hand laid flat against glass, and the mark that very hand leaves.
## Measured once per side from the skinned mesh, so contact needs no hand-tuned offsets.

const FINGERS := ["thumb", "index", "middle", "ring", "pinky"]
## Skin this close to the glass still leaves a mark.
const CONTACT_DEPTH := 0.016
const PIXELS_PER_METRE := 600.0
const STAMP_MARGIN := 0.012

static var _sides: Dictionary = {}

var side := ""
## Finger poses, relative to their parent bones: {bone index: Quaternion}.
var fingers: Dictionary = {}
## Rest basis of the hand bone and of the palm (radial, towards the fingertips, out of the palm).
var hand_rest := Basis.IDENTITY
var palm_rest := Basis.IDENTITY
## Centre of the palm at the contact plane, in the hand bone's frame.
var centre := Vector3.ZERO
## Extent of the hand around that centre in the palm plane.
var bounds := Rect2()
var texture: ImageTexture

static func of(side_name: String, skeleton: Skeleton3D) -> RVWindowHand:
	if not _sides.has(side_name):
		var hand := RVWindowHand.new()
		hand.side = side_name
		hand._measure(skeleton)
		_sides[side_name] = hand
	return _sides[side_name]

func stamp() -> Dictionary:
	return {"texture": texture, "size": bounds.size, "offset": bounds.get_center()}

func _measure(skeleton: Skeleton3D) -> void:
	var hand := skeleton.find_bone("hand_" + side)
	var rest := skeleton.get_bone_global_rest(hand)
	hand_rest = rest.basis
	var middle := skeleton.get_bone_global_rest(skeleton.find_bone("middle_01_" + side)).origin
	var radial := skeleton.get_bone_global_rest(skeleton.find_bone("index_01_" + side)).origin \
		- skeleton.get_bone_global_rest(skeleton.find_bone("pinky_01_" + side)).origin
	var forward := (middle - rest.origin).normalized()
	radial = (radial - forward * radial.dot(forward)).normalized()
	var out := forward.cross(radial) * (1.0 if side == "L" else -1.0)
	# A right-handed frame for both hands; X runs to the thumb on one and away on the other.
	palm_rest = Basis(forward.cross(out), forward, out)
	var origin := rest.origin + (middle - rest.origin) * 0.72
	var skin := _skin(skeleton, hand)
	var poses: Dictionary = {hand: rest}
	for finger: String in FINGERS: _lay_flat(skeleton, finger, radial, forward, out, 0.0, poses)
	# Bend each finger until its pad lies in the plane of the palm.
	var palm_depth := _depth(skin, poses, [hand], origin, out)
	for finger: String in FINGERS:
		var bones := [skeleton.find_bone(finger + "_01_" + side), skeleton.find_bone(finger + "_02_" + side)]
		var low := deg_to_rad(-30.0)
		var high := deg_to_rad(40.0)
		for step in 9:
			var angle := (low + high) * 0.5
			_lay_flat(skeleton, finger, radial, forward, out, angle, poses)
			if _depth(skin, poses, bones, origin, out) > palm_depth: high = angle
			else: low = angle
	for finger: String in FINGERS:
		var first := skeleton.find_bone(finger + "_01_" + side)
		var second := skeleton.find_bone(finger + "_02_" + side)
		fingers[first] = (rest.basis.inverse() * poses[first].basis).get_rotation_quaternion()
		fingers[second] = (poses[first].basis.inverse() * poses[second].basis).get_rotation_quaternion()
	var plane := -INF
	for vertex: Dictionary in skin.vertices: plane = maxf(plane, (_place(vertex, poses) - origin).dot(out))
	centre = rest.affine_inverse() * (origin + out * plane)
	_draw_stamp(skin, poses, origin, plane)

## Both joints of a finger along the palm, tilted towards the glass by `angle`.
func _lay_flat(skeleton: Skeleton3D, finger: String, radial: Vector3, forward: Vector3, out: Vector3, angle: float, poses: Dictionary) -> void:
	var parent := skeleton.find_bone("hand_" + side)
	for joint in ["_01_", "_02_"]:
		var bone := skeleton.find_bone(finger + joint + side)
		var rest := skeleton.get_bone_global_rest(bone)
		var direction := (radial * 0.8 + forward * 0.6).normalized()
		if finger != "thumb":
			var axis := rest.basis.y.normalized()
			direction = (forward + radial * axis.dot(radial) * 1.5).normalized()
		direction = direction * cos(angle) + out * sin(angle)
		var turned := Basis(Quaternion(rest.basis.y.normalized(), direction.normalized())) * rest.basis
		var offset := skeleton.get_bone_global_rest(parent).affine_inverse() * rest.origin
		poses[bone] = Transform3D(turned, poses[parent] * offset)
		parent = bone

## The triangles that belong to this hand, with vertices bound to its bones.
func _skin(skeleton: Skeleton3D, hand: int) -> Dictionary:
	var mesh := skeleton.get_node("PLAYER_Mesh") as MeshInstance3D
	var owned := {hand: true}
	for finger: String in FINGERS:
		for joint in ["_01_", "_02_"]: owned[skeleton.find_bone(finger + joint + side)] = true
	var binds: Array[Dictionary] = []
	for index in mesh.skin.get_bind_count():
		var bone := mesh.skin.get_bind_bone(index)
		if bone < 0: bone = skeleton.find_bone(mesh.skin.get_bind_name(index))
		binds.append({"bone": bone, "pose": mesh.skin.get_bind_pose(index)})
	var vertices: Array[Dictionary] = []
	var triangles := PackedInt32Array()
	for surface in mesh.mesh.get_surface_count():
		var arrays := mesh.mesh.surface_get_arrays(surface)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var per_vertex := bones.size() / points.size()
		var remap: Dictionary = {}
		for index in points.size():
			var parts: Array[Dictionary] = []
			var held := 0.0
			var lead := -1
			var lead_weight := 0.0
			for slot in per_vertex:
				var weight := weights[index * per_vertex + slot]
				if weight <= 0.0: continue
				var bind := binds[bones[index * per_vertex + slot]]
				if not owned.has(bind.bone): continue
				held += weight
				parts.append({"bone": bind.bone, "at": bind.pose * points[index], "weight": weight})
				if weight > lead_weight:
					lead_weight = weight
					lead = bind.bone
			if held < 0.6: continue
			for part in parts: part.weight /= held
			remap[index] = vertices.size()
			vertices.append({"parts": parts, "bone": lead})
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for corner in range(0, indices.size(), 3):
			if remap.has(indices[corner]) and remap.has(indices[corner + 1]) and remap.has(indices[corner + 2]):
				for step in 3: triangles.append(remap[indices[corner + step]])
	return {"vertices": vertices, "triangles": triangles}

static func _place(vertex: Dictionary, poses: Dictionary) -> Vector3:
	var result := Vector3.ZERO
	for part: Dictionary in vertex.parts: result += (poses[part.bone] * part.at) * part.weight
	return result

static func _depth(skin: Dictionary, poses: Dictionary, bones: Array, origin: Vector3, out: Vector3) -> float:
	var deepest := -INF
	for vertex: Dictionary in skin.vertices:
		if vertex.bone in bones: deepest = maxf(deepest, (_place(vertex, poses) - origin).dot(out))
	return deepest

func _draw_stamp(skin: Dictionary, poses: Dictionary, origin: Vector3, plane: float) -> void:
	var points := PackedVector3Array()
	var least := Vector2(INF, INF)
	var most := -least
	for vertex: Dictionary in skin.vertices:
		var local := palm_rest.inverse() * (_place(vertex, poses) - origin)
		points.append(Vector3(local.x, local.y, plane - local.z))
		least = least.min(Vector2(local.x, local.y))
		most = most.max(Vector2(local.x, local.y))
	bounds = Rect2(least, most - least).grow(STAMP_MARGIN)
	var size := Vector2i((bounds.size * PIXELS_PER_METRE).ceil())
	var image := Image.create(size.x, size.y, false, Image.FORMAT_R8)
	var triangles: PackedInt32Array = skin.triangles
	for corner in range(0, triangles.size(), 3):
		var a := points[triangles[corner]]
		var b := points[triangles[corner + 1]]
		var c := points[triangles[corner + 2]]
		if minf(a.z, minf(b.z, c.z)) > CONTACT_DEPTH: continue
		var pa := _pixel(a)
		var pb := _pixel(b)
		var pc := _pixel(c)
		var area := (pb - pa).cross(pc - pa)
		if absf(area) < 0.001: continue
		for y in range(maxi(0, floori(minf(pa.y, minf(pb.y, pc.y)))), mini(size.y - 1, ceili(maxf(pa.y, maxf(pb.y, pc.y)))) + 1):
			for x in range(maxi(0, floori(minf(pa.x, minf(pb.x, pc.x)))), mini(size.x - 1, ceili(maxf(pa.x, maxf(pb.x, pc.x)))) + 1):
				var at := Vector2(x + 0.5, y + 0.5)
				var u := (pb - at).cross(pc - at) / area
				var v := (pc - at).cross(pa - at) / area
				var w := 1.0 - u - v
				if minf(u, minf(v, w)) < -0.02: continue
				# The heel of the hand rounds off instead of ending at the cuff.
				var local := Vector2(at.x, size.y - at.y) / PIXELS_PER_METRE - Vector2(size.x * 0.5 / PIXELS_PER_METRE, STAMP_MARGIN)
				var heel := smoothstep(0.004, 0.03, local.y - local.x * local.x * 9.0)
				var contact := heel - heel * smoothstep(CONTACT_DEPTH * 0.2, CONTACT_DEPTH, a.z * u + b.z * v + c.z * w)
				if contact > image.get_pixel(x, y).r: image.set_pixel(x, y, Color(contact, 0.0, 0.0))
	# A soft edge: skin spreads the grease a little past where it touched.
	image.resize(size.x / 4, size.y / 4, Image.INTERPOLATE_LANCZOS)
	image.resize(size.x, size.y, Image.INTERPOLATE_CUBIC)
	image.generate_mipmaps()
	texture = ImageTexture.create_from_image(image)

func _pixel(point: Vector3) -> Vector2:
	return Vector2(point.x - bounds.position.x, bounds.end.y - point.y) * PIXELS_PER_METRE
