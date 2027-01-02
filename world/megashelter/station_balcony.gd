extends "res://world/megashelter/station_room.gd"
## An open bay in the thick facade of a relay station's bridge, with a parapet toward
## the front yard. The origin is the middle of its floor; +Z looks out.
const PARAPET := 1.0
const FACADE := Color("71767a") ## Cast concrete as weathered as the cassettes around it.

func assemble_balcony(size: Vector3) -> void:
	_built = true
	room_id = &"balcony"
	function_id = "balcony"
	footprint = Vector2(size.x, size.z)
	clear_height = size.y
	_prepare_room()
	var half := footprint * 0.5
	_box(Vector3(0, -0.15, 0.05), Vector3(size.x + 0.6, 0.3, size.z + 0.1), 0, true)
	_box(Vector3(0, size.y + 0.15, 0.05), Vector3(size.x + 0.6, 0.3, size.z + 0.1), 0, true)
	for side: float in [-1.0, 1.0]: _box(Vector3(side * (half.x + 0.15), size.y * 0.5, 0.05), Vector3(0.3, size.y, size.z + 0.1), 0, true)
	_parapet(size.x, half.y)
	_finish_batches()
	_batches.clear()

func _parapet(wide: float, front: float) -> void:
	_piece(Vector3(0, PARAPET * 0.5, front - 0.12), Vector3(wide, PARAPET, 0.24), 0, "bevel", true)
	_piece(Vector3(0, PARAPET + 0.12, front - 0.12), Vector3(wide, 0.06, 0.08), 2, "bevel", true)
	for step in 5: _piece(Vector3((step - 2) * wide * 0.23, PARAPET + 0.05, front - 0.12), Vector3(0.05, 0.12, 0.05), 2)

## It stands in the weather like the facade around it.
func _material(index: int) -> Material:
	var material: ShaderMaterial = super(index)
	if index < 3: material.shader = SURFACE
	if index == 0:
		material.set_shader_parameter("interior_formwork", false)
		material.set_shader_parameter("exterior_shell", true)
		material.set_shader_parameter("panel_range", MegashelterKit.PANEL_RANGE)
		material.set_shader_parameter("base_color", FACADE)
	return material
