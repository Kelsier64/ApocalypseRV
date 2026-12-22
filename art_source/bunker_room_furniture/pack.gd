extends SceneTree
## Convert the audited Blender exports to compressed meshes with the shared bunker finishes.

const WORK := "res://.godot/room-furniture-work/"
const OUTPUT := "res://assets/models/bunker_room_furniture/"
const COLLISION := "res://world/poi_kit/furniture/bunker/collision/"
const JUNCTION := preload("res://assets/models/bunker_fittings/junction_box.res")
const PLANKS := preload("res://assets/materials/building_kit/planks_albedo.jpg")
const PARTS := {
	"chair": ["SteelChair"],
	"bench": ["MessBench"],
	"table": ["MessTable"],
	"workbench": ["VicedWorkbench"],
	"filters": ["FilterSkid"],
	"emergency": ["EmergencyCase", "EmergencyLens"],
}


func _initialize() -> void:
	var finishes := {}
	for index in JUNCTION.get_surface_count():
		var original := JUNCTION.surface_get_material(index) as StandardMaterial3D
		finishes[original.resource_name] = original
	finishes["Steel"] = finishes.Zinc
	for entry: Array in [["Rolled", "Enamel", "798477"], ["Cast", "Iron", "545c56"], ["Oxide", "Iron", "775c47"]]:
		var finish := finishes[entry[1]].duplicate() as StandardMaterial3D
		finish.resource_name = entry[0]
		finish.albedo_color = Color(entry[2])
		finishes[entry[0]] = finish
	var wood := StandardMaterial3D.new()
	wood.resource_name = "Wood"
	wood.albedo_texture = PLANKS
	wood.albedo_color = Color("8d8272")
	wood.roughness = 0.88
	wood.uv1_scale = Vector3.ONE * 0.35
	finishes["Wood"] = wood
	var lens := StandardMaterial3D.new()
	lens.resource_name = "Lens"
	lens.albedo_color = Color("6e1c16")
	lens.roughness = 0.3
	lens.emission_enabled = true
	lens.emission = Color("d8301f")
	lens.emission_energy_multiplier = 1.4
	finishes["Lens"] = lens
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	for model: String in PARTS:
		if not _pack(model, finishes):
			quit(1)
			return
	# Stacked crates use the visible shape so their staggered edges can be climbed as seen.
	var crate := preload("res://assets/models/bunker_fittings/cargo_crate.res") as ArrayMesh
	ResourceSaver.save(crate.create_trimesh_shape(), COLLISION + "cargo_crate.res", ResourceSaver.FLAG_COMPRESS)
	print("PACKED ", PARTS.size())
	quit()


func _pack(model: String, finishes: Dictionary) -> bool:
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	if document.append_from_file(WORK + model + ".glb", state) != OK: return false
	var scene := document.generate_scene(state)
	for part: String in PARTS[model]:
		var node := scene.find_child(part, true, false) as MeshInstance3D
		var mesh := node.mesh as ArrayMesh
		for index in mesh.get_surface_count():
			var slot := mesh.surface_get_material(index).resource_name
			if not finishes.has(slot):
				push_error("Unknown Blender finish " + slot)
				return false
			mesh.surface_set_material(index, finishes[slot])
		var file := part.to_snake_case() + ".res"
		if ResourceSaver.save(mesh, OUTPUT + file, ResourceSaver.FLAG_COMPRESS) != OK: return false
		if model != "emergency" and ResourceSaver.save(mesh.create_trimesh_shape(), COLLISION + file, ResourceSaver.FLAG_COMPRESS) != OK: return false
		print("MESH ", part, " ", mesh.get_aabb())
	scene.free()
	return true
