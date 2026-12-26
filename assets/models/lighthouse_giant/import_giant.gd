@tool
extends EditorScenePostImport
## Loops the standing and walking clips and gives the plain Blender materials the
## project's surface textures. Vertex colours carry the dirt, rust and creases.
const LOOPS := ["idle", "walk", "chase", "turn"]
const KIT := "res://assets/materials/building_kit/"
## material: albedo texture, normal texture, normal strength, texture repeats per metre
const SURFACES := {
	"Flesh": ["", "plaster_normal.jpg", 1.6, 0.45],
	"Paint": ["steel_albedo.jpg", "steel_normal.jpg", 0.8, 0.6],
	"Steel": ["steel_albedo.jpg", "steel_normal.jpg", 1.0, 0.8],
}

func _post_import(scene: Node) -> Object:
	for node: Node in scene.find_children("*", "AnimationPlayer", true, false):
		var player := node as AnimationPlayer
		for clip in player.get_animation_list():
			player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR if String(clip) in LOOPS else Animation.LOOP_NONE
	for node: Node in scene.find_children("*", "MeshInstance3D", true, false):
		var mesh := (node as MeshInstance3D).mesh
		for surface in mesh.get_surface_count():
			var material := mesh.surface_get_material(surface) as StandardMaterial3D
			if material == null: continue
			material.vertex_color_use_as_albedo = material.resource_name != "LampGlass"
			if not SURFACES.has(material.resource_name): continue
			var look: Array = SURFACES[material.resource_name]
			if not look[0].is_empty(): material.albedo_texture = load(KIT + look[0])
			material.normal_enabled = true
			material.normal_texture = load(KIT + look[1])
			material.normal_scale = look[2]
			material.uv1_scale = Vector3.ONE * look[3]
	return scene
