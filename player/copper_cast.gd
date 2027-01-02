extends RefCounted
class_name CopperCast

var pose: Array[Transform3D] = []
var at: Transform3D
var parts: Array[Dictionary] = []
## Leave the visible pose here, independent of the controller that goes back to the printer.
static func leave(player: CharacterBody3D) -> Node3D:
	var visual := player.get_node("Visuals") as PlayerModelVisual
	var rig := visual.skeleton
	var record := CopperCast.new()
	record.at = rig.global_transform
	for bone in rig.get_bone_count():
		record.pose.append(rig.get_bone_pose(bone))
	for source in visual.source_meshes:
		if source.visible and source.mesh != null:
			record.parts.append({"mesh": source.mesh, "skin": source.skin, "at": source.global_transform})
	return record.restore(WorldEntities.get_container(player), rig)

func restore(parent: Node3D, rig: Skeleton3D) -> Skeleton3D:
	var cast := Skeleton3D.new()
	cast.name = "CopperCast"
	parent.add_child(cast, true)
	cast.set_meta(&"copper_cast", self)
	cast.global_transform = at
	for bone in rig.get_bone_count():
		cast.add_bone(rig.get_bone_name(bone))
		cast.set_bone_parent(bone, rig.get_bone_parent(bone))
		cast.set_bone_rest(bone, rig.get_bone_rest(bone))
		cast.set_bone_pose(bone, pose[bone])
	var finish := StandardMaterial3D.new()
	# Midtone of the rubbed palm in art_source/bronze_statue/patina.py.
	finish.albedo_color = Color("bd6742")
	finish.metallic = 0.51
	finish.roughness = 0.39
	for source in parts:
		var copy := MeshInstance3D.new()
		copy.mesh = source.mesh
		copy.skin = source.skin
		copy.skeleton = ^".."
		copy.material_override = finish
		cast.add_child(copy)
		copy.global_transform = source.at
	return cast
