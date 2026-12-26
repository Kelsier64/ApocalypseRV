extends "res://player/player_driving_visual.gd"
## Rests the existing skin in a chair: hips on the cushion, feet on the floor, forearms on the arms.
## The chair's Sit* markers say where each part goes, in the chair's axes.

## Returns how far the head moved from standing, in the player's axes.
func settle(actor: CharacterBody3D, skeleton: Skeleton3D, carry: Node, delta: float) -> Vector3:
	active = true
	phase += delta
	skeleton.reset_bone_poses()
	var chair: Node3D = actor.sitting.chair
	var frame := chair.global_basis.orthonormalized()
	var pelvis := skeleton.find_bone("pelvis")
	var head := skeleton.find_bone("head")
	var standing := skeleton.get_bone_global_pose(head).origin
	var hip := skeleton.to_local(chair.get_node("SitPelvis").global_position)
	skeleton.set_bone_pose_position(skeleton.find_bone("root"), hip - skeleton.get_bone_global_pose(pelvis).origin)
	var spine := skeleton.find_bone("spine_01")
	var base := skeleton.get_bone_global_pose(spine).basis
	# Leaning back rests the shoulders on the canvas, with slow breathing.
	var lean := Basis(skeleton.global_basis.inverse() * frame.x, .20 + sin(phase * 1.3) * .006)
	carry._set_global_rotation(spine, (lean * base).get_rotation_quaternion(), 1.0)
	carry.grip_kind = "small"
	for side: String in ["L", "R"]:
		var mirror := Vector3(-1, 1, 1) if side == "L" else Vector3.ONE
		_leg(side, frame, chair.to_global(chair.get_node("SitAnkle").position * mirror), Vector3(0, 1, -.35), 0.0, skeleton, carry)
		if actor.body_state.has_part(&"left_arm" if side == "L" else &"right_arm"):
			carry._arm(side, chair.to_global(chair.get_node("SitPalm").position * mirror), 1.0)
	var moved := skeleton.to_global(skeleton.get_bone_global_pose(head).origin) - skeleton.to_global(standing)
	return actor.global_basis.orthonormalized().inverse() * moved
