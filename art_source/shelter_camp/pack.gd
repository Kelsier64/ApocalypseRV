extends SceneTree
## Convert the Blender exports to compressed meshes with muted cloth and luggage finishes.

const WORK := "res://.godot/shelter-camp-work/"
const OUTPUT := "res://assets/models/shelter_camp/"
const COLLISION := "res://world/poi_kit/furniture/bunker/collision/"
const JUNCTION := preload("res://assets/models/bunker_fittings/junction_box.res")
const PARTS := {"screen": "BlanketScreen", "bedroll": "Bedroll", "luggage": "Luggage"}
const PLAIN := {
	"Blanket": "4b514c", "Ticking": "77766a", "Coat": "33383a",
	"Hide": "42362c", "Fibre": "4d5046", "Strap": "25221f",
}


func _initialize() -> void:
	var finishes := {}
	for index in JUNCTION.get_surface_count():
		var original := JUNCTION.surface_get_material(index) as StandardMaterial3D
		finishes[original.resource_name] = original
	for slot: String in PLAIN:
		var finish := StandardMaterial3D.new()
		finish.resource_name = slot
		finish.albedo_color = Color(PLAIN[slot])
		finish.roughness = 0.72 if slot in ["Hide", "Strap"] else 0.96
		finish.metallic_specular = 0.25
		finishes[slot] = finish
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	for model: String in PARTS:
		if not _pack(model, PARTS[model], finishes):
			quit(1)
			return
	quit()


func _pack(model: String, part: String, finishes: Dictionary) -> bool:
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	if document.append_from_file(WORK + model + ".glb", state) != OK: return false
	var scene := document.generate_scene(state)
	var mesh := (scene.find_child(part, true, false) as MeshInstance3D).mesh as ArrayMesh
	for index in mesh.get_surface_count():
		var slot := mesh.surface_get_material(index).resource_name
		if not finishes.has(slot):
			push_error("Unknown Blender finish " + slot)
			return false
		mesh.surface_set_material(index, finishes[slot])
	var file := part.to_snake_case() + ".res"
	if ResourceSaver.save(mesh, OUTPUT + file, ResourceSaver.FLAG_COMPRESS) != OK: return false
	if ResourceSaver.save(mesh.create_trimesh_shape(), COLLISION + file, ResourceSaver.FLAG_COMPRESS) != OK: return false
	print("MESH ", part, " ", mesh.get_aabb())
	scene.free()
	return true
