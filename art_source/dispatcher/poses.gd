extends SceneTree
## Sample the same authored frame as PrintedPlayerBody._build_injury_templates.
func _init() -> void:
	_sample.call_deferred()

func _sample() -> void:
	var source := preload("res://assets/models/player_test_v020/player_export_test_v020.glb").instantiate()
	var clips := preload("res://assets/models/player_animations_v021/player_animations_v021.glb").instantiate()
	root.add_child(source)
	var animation: AnimationPlayer = source.get_node("AnimationPlayer")
	animation.add_animation_library("stand", clips.get_node("AnimationPlayer").get_animation_library(""))
	animation.add_animation_library("crouch", preload("res://assets/animations/player/crouch_bent.res"))
	var skeleton: Skeleton3D = source.get_node("PLAYER_Rig/Skeleton3D")
	var skin: Skin = skeleton.get_node("PLAYER_Mesh").skin
	var poses := {}
	for pose in ["stand", "crouch"]:
		animation.play(pose + "/idle")
		animation.advance(0.0)
		skeleton.force_update_all_bone_transforms()
		var matrices := {}
		for i in skin.get_bind_count():
			var bone := skin.get_bind_name(i)
			var t := skeleton.get_bone_global_pose(skeleton.find_bone(bone)) * skin.get_bind_pose(i)
			matrices[bone] = [[t.basis.x.x, t.basis.y.x, t.basis.z.x, t.origin.x],
				[t.basis.x.y, t.basis.y.y, t.basis.z.y, t.origin.y],
				[t.basis.x.z, t.basis.y.z, t.basis.z.z, t.origin.z], [0, 0, 0, 1]]
		poses[pose] = matrices
	var file := FileAccess.open("res://.godot/dispatch/poses.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(poses))
	source.free()
	clips.free()
	quit()
