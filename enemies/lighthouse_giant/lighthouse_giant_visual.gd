extends Node3D
class_name LighthouseGiantVisual
## The rigged model: samples its clips on demand and turns the lamp head in its fork.
## The controller owns time; nothing here plays by itself.
const LAMP_EMISSION := 14.0
var skeleton: Skeleton3D
var animation: AnimationPlayer
var _glass: StandardMaterial3D
var _bones := {}

func _ready() -> void:
	var model := $ModelOffset/Rig
	skeleton = model.find_child("Skeleton3D", true, false) as Skeleton3D
	animation = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	animation.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for index in skeleton.get_bone_count(): _bones[String(skeleton.get_bone_name(index))] = index
	var lens := model.find_child("LampGlass", true, false) as MeshInstance3D
	_glass = lens.get_active_material(0).duplicate() as StandardMaterial3D
	lens.material_override = _glass
	set_lamp(1.0)

func set_lamp(power: float) -> void:
	_glass.emission_energy_multiplier = LAMP_EMISSION * power

func duration(clip: String) -> float:
	return animation.get_animation(clip).length

func sample(clip: String, time: float) -> void:
	# Runtime reach and lamp aim change bones without tracks; start from rest.
	skeleton.reset_bone_poses()
	if animation.current_animation != clip: animation.play(clip, 0.0)
	animation.seek(clampf(time, 0.0, duration(clip)), true)
	animation.advance(0.0)
	skeleton.force_update_all_bone_transforms()

func bone_world(bone: String) -> Transform3D:
	return skeleton.global_transform * skeleton.get_bone_global_pose(_bones[bone])

func capture_pose() -> Array[Transform3D]:
	var pose: Array[Transform3D] = []
	for index in skeleton.get_bone_count(): pose.append(skeleton.get_bone_pose(index))
	return pose

## Mixes the current pose toward an earlier one: weight 1 is the earlier pose.
func blend_from(pose: Array[Transform3D], weight: float) -> void:
	for index in pose.size():
		var now := skeleton.get_bone_pose(index)
		skeleton.set_bone_pose_position(index, now.origin.lerp(pose[index].origin, weight))
		skeleton.set_bone_pose_rotation(index, now.basis.get_rotation_quaternion().slerp(pose[index].basis.get_rotation_quaternion(), weight))
	skeleton.force_update_all_bone_transforms()

## Turns the fork and tilts the drum so the lamp faces a world direction, whatever
## the neck does. Returns the middle of the glass.
func aim_lamp(direction: Vector3) -> Vector3:
	var local := (skeleton.global_basis.inverse() * direction).normalized()
	var yaw := Basis(Vector3.UP, atan2(local.x, local.z))
	_turn("yoke", yaw)
	_turn("lamp", yaw * Basis(Vector3.RIGHT, -asin(clampf(local.y, -1.0, 1.0))))
	return bone_world("lamp").origin + direction * 0.7

func _turn(bone: String, turn: Basis) -> void:
	var index: int = _bones[bone]
	var parent := skeleton.get_bone_global_pose(skeleton.get_bone_parent(index)).basis
	var wanted := turn * skeleton.get_bone_global_rest(index).basis
	skeleton.set_bone_pose_rotation(index, (parent.inverse() * wanted).get_rotation_quaternion())
	skeleton.force_update_all_bone_transforms()
