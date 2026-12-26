class_name RVWindowVisitor
extends Node3D
## The body at the glass: the player's own model, posed by contact. It is a child of the
## glass in the pane's frame (+Z into the cabin), so it can only ever be at a real window.
## Presentation only. It has no collision and no group, and only the player's own camera
## draws it, so no mirror, monster or search outside can find it.

enum Reach {FACE, HANDS}
const BODY := preload("res://assets/models/player_test_v020/player_export_test_v020.glb")
const GAP := 0.001
## Feet to the middle of the faceplate when leaning on the glass.
const FACE_HEIGHT := 1.455
## A little more on tiptoe.
const FACE_RISE := 0.12
const FACE_HALF := Vector2(0.10, 0.10)
const PALM_HALF := Vector2(0.06, 0.09)
## Feet to a palm at full stretch, and how far up the side it can climb to get its hands on
## the glass. The windows are about three metres above level ground.
const PALM_HEIGHT := 1.74
const CLIMB := 1.75
const HOOD_HEIGHT := 1.6
const LEAN := deg_to_rad(25.0)
const LEAN_REACHING := deg_to_rad(2.0)
const REACHING_DISTANCE := 0.25
const SHOULDER_LIFT := deg_to_rad(15.0)
const HEAD_YAW := deg_to_rad(11.0)
const HEAD_PITCH := deg_to_rad(9.0)
const HEAD_SPEED := 2.2
const WITHDRAW_SECONDS := 1.2
const WITHDRAW_DISTANCE := 1.1
const WITHDRAW_DROP := 0.3
## The cabin's lamps give no bounce light, so a weak one just inside the glass stands in for
## it. It lights only this body, and the body leaves its range as it backs off.
const GLOW_ENERGY := {Reach.FACE: 0.26, Reach.HANDS: 0.5}
const GLOW_RANGE := 1.1
const GLOW_AT := Vector3(0.0, 0.16, 0.5)

static var _face: PackedVector3Array

var reach := Reach.FACE
## 0 pressed against the glass, 1 gone into the dark.
var withdrawn := 0.0
var skeleton: Skeleton3D
var _body: Node3D
var _meshes: Array[MeshInstance3D] = []
var _foot := Vector2.ZERO
var _palms: Dictionary = {}
var _look := Vector2.ZERO
var _age := 0.0
var _distance := 0.0
var _head := -1

## `palms` maps "L" and "R" to a pose on the glass, X/Y in the plane and Z out of the palm.
func configure(kind: Reach, foot: Vector2, palms: Dictionary) -> void:
	reach = kind
	_foot = foot
	_palms = palms

func _ready() -> void:
	_body = BODY.instantiate()
	add_child(_body)
	var clips := _body.get_node("AnimationPlayer") as AnimationPlayer
	clips.stop()
	clips.active = false
	skeleton = _body.get_node("PLAYER_Rig/Skeleton3D")
	skeleton.reset_bone_poses()
	_head = skeleton.find_bone("head")
	for mesh: MeshInstance3D in _body.find_children("*", "MeshInstance3D", true, false):
		mesh.layers = PlayerModelVisual.LOCAL_VIEW_LAYER
		_meshes.append(mesh)
	var glow := OmniLight3D.new()
	glow.name = "CabinGlow"
	glow.light_color = Color("e8dcc4")
	glow.light_energy = GLOW_ENERGY[reach]
	glow.light_specular = 0.2
	glow.omni_range = GLOW_RANGE
	glow.light_cull_mask = PlayerModelVisual.LOCAL_VIEW_LAYER
	glow.light_volumetric_fog_energy = 0.0
	glow.set_meta(&"first_person_light_copy", true) # Not a lamp to anything that senses light.
	add_child(glow)
	if _face.is_empty(): _face = _measure_face(skeleton)
	pose(0.0, Vector3.INF)
	glow.position = to_local(witness_point()) + GLOW_AT

## Moves the body on by `delta`; `eye` is the watcher's camera in world space, or INF.
func pose(delta: float, eye: Vector3) -> void:
	_age += delta
	var leaving := smoothstep(0.0, 1.0, withdrawn)
	var lean := (LEAN if reach == Reach.FACE else LEAN_REACHING) + sin(_age * 1.7) * 0.004
	lean *= 1.0 - leaving
	for bone in skeleton.get_bone_count(): skeleton.reset_bone_pose(bone)
	_turn("spine_01", Basis(Vector3.RIGHT, lean * 0.6))
	_turn("spine_02", Basis(Vector3.RIGHT, lean))
	_body.position = Vector3(_foot.x, _foot.y - WITHDRAW_DROP * leaving, _body.position.z)
	var wanted := Vector2.ZERO
	if eye.is_finite():
		var to_eye := to_local(eye) - _skull()
		wanted.x = clampf(atan2(to_eye.x, to_eye.z), -HEAD_YAW, HEAD_YAW)
		wanted.y = clampf(atan2(to_eye.y, Vector2(to_eye.x, to_eye.z).length()), -HEAD_PITCH, HEAD_PITCH)
	_look = _look.lerp(wanted, 1.0 - exp(-HEAD_SPEED * delta)) if delta > 0.0 else wanted
	var turn := Basis(Vector3.UP, _look.x) * Basis(Vector3.RIGHT, -_look.y)
	if reach == Reach.HANDS:
		_turn("clavicle_L", Basis(Vector3.BACK, SHOULDER_LIFT * (1.0 - leaving)))
		_turn("clavicle_R", Basis(Vector3.BACK, -SHOULDER_LIFT * (1.0 - leaving)))
	_turn("neck_01", Basis(Vector3.RIGHT, lean * 0.6))
	_turn("neck_02", Basis(Vector3.RIGHT, lean * 0.3))
	_turn("head", turn)
	# The faceplate decides where the body stands: its foremost point touches the glass.
	if reach == Reach.FACE: _distance = _face_front()
	else: _distance = REACHING_DISTANCE
	_body.position.z = -GAP - _distance - WITHDRAW_DISTANCE * leaving * withdrawn
	for side: String in ["L", "R"]:
		if _palms.has(side): _press(side, _palms[side], leaving)
	var fade := smoothstep(0.45, 1.0, withdrawn)
	for mesh in _meshes: mesh.transparency = fade

## Farthest the faceplate and the palms reach into the cabin; negative is outside the glass.
func deepest() -> float:
	var front := _body.position.z + _face_front() if reach == Reach.FACE else -INF
	for side: String in _palms:
		var hand := RVWindowHand.of(side, skeleton)
		front = maxf(front, _to_pane(skeleton.get_bone_global_pose(skeleton.find_bone("hand_" + side)) * hand.centre).z)
	return front

func face_point() -> Vector3:
	return to_global(_skull() + Vector3(0.0, 0.08, 0.1))

## A point the watcher has to see for the visit to count.
func witness_point() -> Vector3:
	if reach == Reach.FACE: return face_point()
	var middle := Vector3.ZERO
	for side: String in _palms: middle += (_palms[side] as Transform3D).origin
	return to_global(middle / maxi(1, _palms.size()))

func _skull() -> Vector3:
	return _to_pane(skeleton.get_bone_global_pose(_head).origin)

func _to_pane(point: Vector3) -> Vector3:
	return _body.transform * (_rig() * point)

func _rig() -> Transform3D:
	return (skeleton.get_parent() as Node3D).transform * skeleton.transform

func _face_front() -> float:
	var head := _rig() * skeleton.get_bone_global_pose(_head)
	var front := -INF
	for point in _face: front = maxf(front, (head * point).z)
	return front

## Vertices on the front of the faceplate and the hood rim, in the head bone's frame.
static func _measure_face(rig: Skeleton3D) -> PackedVector3Array:
	var result := PackedVector3Array()
	var head := rig.get_bone_global_rest(rig.find_bone("head")).affine_inverse()
	for part in ["PLAYER_Skin_Mask", "PLAYER_Skin_Hood"]:
		var mesh := rig.get_node(NodePath(part)) as MeshInstance3D
		for surface in mesh.mesh.get_surface_count():
			for point: Vector3 in mesh.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]:
				if point.z > 0.01: result.append(head * point)
	return result

## Sets a bone to its rest orientation turned by `turn`, whatever its parents do.
func _turn(bone_name: String, turn: Basis) -> void:
	var bone := skeleton.find_bone(bone_name)
	_orient(bone, turn * skeleton.get_bone_global_rest(bone).basis)

func _orient(bone: int, basis_now: Basis) -> void:
	var parent := skeleton.get_bone_global_pose(skeleton.get_bone_parent(bone)).basis.get_rotation_quaternion()
	skeleton.set_bone_pose_rotation(bone, parent.inverse() * basis_now.orthonormalized().get_rotation_quaternion())

## Two-bone reach that ends with the palm flat on the glass; `away` lets go of it.
func _press(side: String, palm: Transform3D, away: float) -> void:
	var hand_shape := RVWindowHand.of(side, skeleton)
	var upper := skeleton.find_bone("upper_arm_" + side)
	var forearm := skeleton.find_bone("forearm_" + side)
	var hand := skeleton.find_bone("hand_" + side)
	var to_rig := (_body.transform * _rig()).affine_inverse()
	var hanging := skeleton.get_bone_global_pose(hand)
	var grip := to_rig.basis.orthonormalized() * palm.basis * hand_shape.palm_rest.inverse() * hand_shape.hand_rest
	var wrist := to_rig * (palm.origin - Vector3(0.0, 0.0, GAP)) - grip * hand_shape.centre
	var release := smoothstep(0.0, 0.7, away)
	wrist = wrist.lerp(hanging.origin, release)
	var shoulder := skeleton.get_bone_global_pose(upper).origin
	var a := shoulder.distance_to(skeleton.get_bone_global_pose(forearm).origin)
	var b := skeleton.get_bone_global_pose(forearm).origin.distance_to(hanging.origin)
	var axis := (wrist - shoulder).normalized()
	var span := clampf(shoulder.distance_to(wrist), absf(a - b) + 0.001, a + b - 0.002)
	# Elbows drop and swing back, so the forearms clear the sill from outside.
	var pole := Vector3(0.3 if side == "L" else -0.3, -1.0, -0.45)
	var bend := (pole - axis * pole.dot(axis)).normalized()
	var along := (a * a - b * b + span * span) / (2.0 * span)
	_aim(upper, forearm, shoulder + axis * along + bend * sqrt(maxf(0.0, a * a - along * along)))
	_aim(forearm, hand, shoulder + axis * span)
	_orient(hand, Basis(grip.orthonormalized().get_rotation_quaternion().slerp(hanging.basis.get_rotation_quaternion(), release)))
	for bone: int in hand_shape.fingers:
		skeleton.set_bone_pose_rotation(bone, (hand_shape.fingers[bone] as Quaternion).slerp(skeleton.get_bone_rest(bone).basis.get_rotation_quaternion(), release))

func _aim(bone: int, child: int, target: Vector3) -> void:
	var now := skeleton.get_bone_global_pose(bone)
	var from := (skeleton.get_bone_global_pose(child).origin - now.origin).normalized()
	_orient(bone, Basis(Quaternion(from, (target - now.origin).normalized())) * now.basis)
