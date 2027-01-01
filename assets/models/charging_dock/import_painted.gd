@tool
extends EditorScenePostImport
## The build script paints this model. Godot reads that colour only when the
## material asks for it. The steel housing also takes the shared wear.
const WEAR := "res://assets/models/loot_surface_wear.png"

func _post_import(scene: Node) -> Object:
	for instance: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		for surface in instance.mesh.get_surface_count():
			var material := instance.mesh.surface_get_material(surface) as BaseMaterial3D
			if material.resource_name == "Lamp": continue
			material.vertex_color_use_as_albedo = true
			if material.resource_name == "Housing":
				material.albedo_texture = load(WEAR)
				material.uv1_triplanar = true
				material.uv1_scale = Vector3.ONE * 9.0
	return scene
