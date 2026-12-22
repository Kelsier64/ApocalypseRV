extends RefCounted
## Paint, floor and decay for one bunker room, chosen by its purpose and its seed.

const SHADER := preload("res://world/poi_kit/materials/bunker/aged_surface.gdshader")
const SURFACE := preload("res://assets/materials/poi_kit/concrete_albedo.png")
const WALL := preload("res://world/poi_kit/materials/bunker/v2/concrete.tres")
const PAINT := preload("res://world/poi_kit/materials/bunker/v2/paint.tres")
const FLOOR := preload("res://world/poi_kit/materials/bunker/v2/floor.tres")

## Upper wall, lower wall and floor colours. Tiles are edge lengths in metres.
const CIRCULATION := {"wall": Color(0.46, 0.48, 0.43), "paint": Color(0.29, 0.37, 0.30), "floor": Color(0.33, 0.34, 0.30), "peel": 0.35, "damp": 0.55, "streaks": 0.6, "spall": 0.34}
const LIVING := {"wall": Color(0.50, 0.46, 0.38), "paint": Color(0.36, 0.23, 0.18), "floor": Color(0.31, 0.30, 0.27), "peel": 0.42, "damp": 0.4, "streaks": 0.4, "spall": 0.2}
const MEDICAL := {"wall": Color(0.49, 0.54, 0.51), "paint": Color(0.60, 0.64, 0.60), "floor": Color(0.37, 0.40, 0.38), "peel": 0.3, "damp": 0.35, "streaks": 0.45, "spall": 0.14, "paint_tile": 0.15, "floor_tile": 0.3}
const STORAGE := {"wall": Color(0.41, 0.41, 0.38), "paint": Color(0.43, 0.35, 0.20), "floor": Color(0.32, 0.31, 0.28), "peel": 0.62, "damp": 0.5, "streaks": 0.65, "spall": 0.34}
const MACHINE := {"wall": Color(0.41, 0.44, 0.44), "paint": Color(0.21, 0.29, 0.35), "floor": Color(0.33, 0.22, 0.18), "peel": 0.45, "damp": 0.6, "streaks": 0.8, "spall": 0.26}
const COMMAND := {"wall": Color(0.43, 0.46, 0.45), "paint": Color(0.15, 0.22, 0.24), "floor": Color(0.25, 0.27, 0.27), "peel": 0.22, "damp": 0.3, "streaks": 0.35, "spall": 0.14, "floor_tile": 0.45}
const GUARD := {"wall": Color(0.45, 0.45, 0.38), "paint": Color(0.33, 0.30, 0.19), "floor": Color(0.30, 0.31, 0.28), "peel": 0.32, "damp": 0.4, "streaks": 0.45, "spall": 0.2}
const FINISHES := {
	&"small_01": GUARD,
	&"small_02": STORAGE,
	&"small_03": MEDICAL,
	&"medium_01": LIVING,
	&"medium_02": MEDICAL,
	&"large_01": STORAGE,
	&"large_02": MACHINE,
	&"hall_01": COMMAND,
	&"hall_02": MACHINE,
	&"hall_03": LIVING,
}


## Run before sockets are sealed. Sealed doorways copy the room's wall and paint.
static func apply(room: PoiRoom, layout_seed: int, room_id: String) -> void:
	var finish: Dictionary = FINISHES.get(room.room_id, CIRCULATION)
	var rng := RandomNumberGenerator.new()
	rng.seed = ("bunker-finish-v1:%d:%s" % [layout_seed, room_id]).sha256_text().substr(0, 15).hex_to_int()
	# One room can be nearly intact and the next one ruined.
	var decay := rng.randf_range(0.45, 1.5)
	var shade := rng.randf_range(0.88, 1.1)
	var offset := Vector3(rng.randf_range(0, 400), rng.randf_range(0, 400), rng.randf_range(0, 400)).floor()
	var materials := {
		WALL: _surface(room, finish.wall * shade, finish, decay, offset),
		PAINT: _surface(room, finish.paint * shade, finish, decay, offset),
		FLOOR: _surface(room, finish.floor, finish, decay, offset),
	}
	materials[PAINT].set_shader_parameter("gloss", 0.5)
	materials[PAINT].set_shader_parameter("tile", finish.get("paint_tile", 0.0))
	materials[FLOOR].set_shader_parameter("tile", finish.get("floor_tile", 0.0))
	materials[FLOOR].set_shader_parameter("spall", 0.0)
	materials[FLOOR].set_shader_parameter("gloss", 0.3)
	for mesh in room.get_node("Visuals").get_children():
		if mesh is MeshInstance3D and materials.has(mesh.material_override):
			mesh.material_override = materials[mesh.material_override]


static func _surface(room: PoiRoom, coat: Color, finish: Dictionary, decay: float, offset: Vector3) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter("surface", SURFACE)
	material.set_shader_parameter("coat", Color(coat, 1.0))
	for amount: String in ["peel", "damp", "streaks", "spall"]:
		material.set_shader_parameter(amount, clampf(finish[amount] * decay, 0.0, 0.95))
	material.set_shader_parameter("floor_y", room.global_position.y)
	material.set_shader_parameter("room_height", room.clear_height)
	material.set_shader_parameter("room_offset", offset)
	return material
