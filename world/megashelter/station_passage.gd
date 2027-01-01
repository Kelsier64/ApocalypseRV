extends "res://world/megashelter/station_room.gd"
## A way through the thick wall of a relay station. The origin is the middle of
## its floor at the inner end; +Z leads out, `rise` metres up.
var rise := 0.0

func assemble_passage(size: Vector3, climb: float) -> void:
	_built = true
	room_id = &"passage"
	function_id = "passage"
	footprint = Vector2(size.x, size.z)
	clear_height = size.y
	rise = climb
	_prepare_room()
	var middle := size.z * 0.5
	var slope := Basis(Vector3.RIGHT, -atan(rise / size.z))
	var long := Vector2(size.z, rise).length()
	var deep := Vector3(0, rise * 0.5, middle) - slope.y * 0.125
	_batches[0].add_piece(Transform3D(slope, deep), {"center": Vector3.ZERO, "size": Vector3(size.x + 0.6, 0.25, long), "material": 0, "shade": 0.9, "shape": "box", "bevel": 0.0})
	_collider(deep, Vector3(size.x + 0.6, 0.25, long), slope)
	_box(Vector3(0, size.y + 0.15, middle), Vector3(size.x + 0.6, 0.3, size.z), 0, true)
	for side: float in [-1.0, 1.0]: # The walls stand just before the steel frame of the gate, or both would show at once.
		_box(Vector3(side * (size.x * 0.5 + 0.14), size.y * 0.5, middle), Vector3(0.3, size.y, size.z), 0, true)
		_box(Vector3(side * (size.x * 0.5 - 0.015), 0.8, middle), Vector3(0.012, 1.6, size.z - 0.1), 1)
		if rise > 0.0 or size.z < 2.0: _piece(Vector3(side * (size.x * 0.5 + 0.06), size.y * 0.5, size.z), Vector3(0.14, size.y, 0.22), 2, "bevel")
	if rise > 0.0 or size.z < 2.0: _piece(Vector3(0, size.y + 0.06, size.z), Vector3(size.x + 0.26, 0.16, 0.22), 2, "bevel")
	if rise > 0.0:
		_piece(Vector3(0, size.y + 0.34, size.z + 0.35), Vector3(size.x + 0.9, 0.12, 1.3), 2, "bevel")
	_finish_batches()
	_batches.clear()

## Seen from outside, these surfaces and the door lie in the outdoor fog.
func _material(index: int) -> Material:
	var material: ShaderMaterial = super(index)
	if index < 3: material.shader = SURFACE
	return material

func face_weather(outside: bool) -> void:
	for index: int in _materials:
		if index < 3: _materials[index].shader = SURFACE if outside else INDOOR
