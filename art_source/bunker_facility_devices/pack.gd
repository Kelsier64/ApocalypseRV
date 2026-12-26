extends SceneTree
## Convert the audited Blender exports to the same compressed ArrayMesh format as the fittings.

const WORK := "res://.godot/facility-work/"
const OUTPUT := "res://assets/models/bunker_facility_devices/"
const JUNCTION := preload("res://assets/models/bunker_fittings/junction_box.res")
const COLLISION := "res://world/poi_kit/furniture/bunker/collision/"
# Each shape is saved relative to the existing CollisionShape3D node.
const COLLIDERS := {
	"generator": ["standby_generator", Transform3D.IDENTITY],
	"fan": ["ventilation_fan", Transform3D(Basis.IDENTITY, Vector3(0, 0.36, 0))],
	"speaker": ["pa_speaker", Transform3D(Basis.IDENTITY, Vector3(0, 0.125, 0))],
	"pipe": ["leaking_pipe", Transform3D(Basis(Vector3.BACK, PI / 2), Vector3(0, 0.1, 0.005))],
}
const PARTS := {
	"steam_pipe": ["SteamPipe"],
	"broken_cable": ["BrokenCable", "StandingWater"],
	"hanging_wire": ["HangingWire"],
	"collapse": ["Collapse"],
	"generator": ["StandbyGenerator"],
	"fan": ["FanCase", "FanRotor"],
	"speaker": ["SpeakerCase", "SpeakerLamp"],
	"terminal": ["TerminalCase", "Display"],
	"alarm_sensor": ["AlarmSensorCase", "AlarmSensorHead", "AlarmSensorLamp"],
	"alarm_box": ["AlarmBoxCase", "AlarmBoxLever", "AlarmBoxLamp"],
	"pipe": ["PipeCasting", "LooseBand", "FallingClamp", "WaterDrop"],
}

func _initialize() -> void:
	var finishes := {}
	for index in JUNCTION.get_surface_count():
		var original := JUNCTION.surface_get_material(index) as StandardMaterial3D
		finishes[original.resource_name] = original
	finishes["Steel"] = finishes.Zinc
	finishes["Key"] = finishes.Rubber
	for entry: Array in [
		["Rolled", "Enamel", "798477"], ["Blade", "Zinc", "819082"],
		["Horn", "Enamel", "7b8374"], ["Cast", "Iron", "545c56"],
		["Oxide", "Iron", "775c47"], ["Scale", "Label", "928b75"], ["Wet", "Iron", "363d39"],
		["Red", "Enamel", "7c3329"], ["RedLens", "Gasket", "3a0f0c"],
		["Glass", "Gasket", "432d20"], ["Water", "Zinc", "748e89"],
	]:
		var finish := finishes[entry[1]].duplicate() as StandardMaterial3D
		finish.resource_name = entry[0]
		finish.albedo_color = Color(entry[2])
		finishes[entry[0]] = finish
	finishes["Concrete"] = preload("res://world/poi_kit/materials/bunker/v2/concrete.tres")
	var fracture := (finishes.Concrete as Material).duplicate() as StandardMaterial3D
	fracture.albedo_color = fracture.albedo_color.lightened(0.16)
	finishes["Fracture"] = fracture
	finishes.Water.albedo_texture = null
	finishes.Water.roughness = 0.14
	var pool := finishes.Water.duplicate() as StandardMaterial3D
	pool.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pool.albedo_color = Color(0.15, 0.23, 0.22, 0.54)
	pool.metallic = 0.16
	pool.roughness = 0.09
	finishes["Pool"] = pool
	finishes.Wet.roughness = 0.27
	var amber := StandardMaterial3D.new()
	amber.albedo_color = Color("c57f42")
	amber.emission_enabled = true
	amber.emission = Color("e38332")
	amber.emission_energy_multiplier = 0.85
	finishes["Amber"] = amber

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	for device: String in PARTS:
		if not OS.get_cmdline_user_args().is_empty() and device not in OS.get_cmdline_user_args(): continue
		if not _pack(device, finishes):
			quit(1)
			return
	quit()

func _pack(device: String, finishes: Dictionary) -> bool:
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	if document.append_from_file(WORK + device + ".glb", state) != OK:
		return false
	var scene := document.generate_scene(state)
	var faces := PackedVector3Array()
	for part: String in PARTS[device]:
		var node := scene.find_child(part, true, false) as MeshInstance3D
		if node == null:
			push_error("Missing mesh " + part)
			scene.free()
			return false
		var mesh := node.mesh as ArrayMesh
		for index in mesh.get_surface_count():
			var slot := mesh.surface_get_material(index).resource_name
			if not finishes.has(slot):
				push_error("Unknown Blender finish " + slot)
				scene.free()
				return false
			mesh.surface_set_material(index, finishes[slot])
		if device in ["steam_pipe", "collapse"]:
			var shape := mesh.create_trimesh_shape()
			if ResourceSaver.save(shape, COLLISION + device + ".res", ResourceSaver.FLAG_COMPRESS) != OK:
				scene.free()
				return false
		if device in ["alarm_sensor", "alarm_box"]: faces.append_array(node.transform * mesh.get_faces())
		if ResourceSaver.save(mesh, OUTPUT + part.to_snake_case() + ".res", ResourceSaver.FLAG_COMPRESS) != OK:
			scene.free()
			return false
	var ok := true
	if not faces.is_empty():
		var body := ConcavePolygonShape3D.new()
		body.set_faces(faces)
		ok = ResourceSaver.save(body, COLLISION + device + ".res", ResourceSaver.FLAG_COMPRESS) == OK
	if COLLIDERS.has(device):
		var proxy := scene.find_child("StaticCollision", true, false) as MeshInstance3D
		var collider_pose: Transform3D = COLLIDERS[device][1]
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(collider_pose.affine_inverse() * proxy.mesh.get_faces())
		var path: String = COLLISION + COLLIDERS[device][0] + ".res"
		ok = ResourceSaver.save(shape, path, ResourceSaver.FLAG_COMPRESS) == OK
	scene.free()
	return ok
