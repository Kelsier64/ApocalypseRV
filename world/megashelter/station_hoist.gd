extends "res://world/megashelter/station_balcony.gd"
## The loading bay of a top-heavy relay station: a hatch in its floor hangs over the front
## yard under a chain hoist, and its far end is open like a balcony. The origin is the
## middle of its floor; +Z looks out.
const RAIL := 1.0
const DEEP := 1.3 ## From the floor down through the soffit.

func assemble_bay(size: Vector3, hatch: Rect2) -> void:
	_built = true
	room_id = &"hoist"
	function_id = "hoist"
	footprint = Vector2(size.x, size.z)
	clear_height = size.y
	_prepare_room()
	var half := footprint * 0.5
	var hole := Rect2(hatch.position - Vector2(0, half.y), hatch.size)
	var middle := hole.get_center()
	var long := size.z + 0.1
	# The floor in four parts around the hatch.
	for side: float in [-1.0, 1.0]:
		var wide := half.x + 0.3 - hole.size.x * 0.5
		_box(Vector3(side * (hole.size.x + wide) * 0.5, -0.15, 0.05), Vector3(wide, 0.3, long), 0, true)
		_box(Vector3(side * (half.x + 0.15), size.y * 0.5, 0.05), Vector3(0.3, size.y, long), 0, true)
	for part: Vector2 in [Vector2(-half.y, hole.position.y), Vector2(hole.end.y, half.y + 0.1)]:
		_box(Vector3(0, -0.15, (part.x + part.y) * 0.5), Vector3(hole.size.x, 0.3, part.y - part.x), 0, true)
	_box(Vector3(0, size.y + 0.15, 0.05), Vector3(size.x + 0.6, 0.3, long), 0, true)
	_parapet(size.x, half.y)
	# The shaft through the soffit, and a steel curb round its edge.
	for side: float in [-1.0, 1.0]:
		_box(Vector3(side * (hole.size.x * 0.5 + 0.1), -0.3 - DEEP * 0.5, middle.y), Vector3(0.2, DEEP, hole.size.y + 0.4), 0)
		_box(Vector3(0, -0.3 - DEEP * 0.5, middle.y + side * (hole.size.y * 0.5 + 0.1)), Vector3(hole.size.x, DEEP, 0.2), 0)
		_piece(Vector3(side * (hole.size.x * 0.5 + 0.08), 0.06, middle.y), Vector3(0.16, 0.14, hole.size.y + 0.32), 2, "bevel")
		_piece(Vector3(0, 0.06, middle.y + side * (hole.size.y * 0.5 + 0.08)), Vector3(hole.size.x, 0.14, 0.16), 2, "bevel")
	_fence(hole.grow(0.1))
	_hoist(middle, size.y)
	_finish_batches()
	_batches.clear()

## Two rails on posts. A person can lean over them, and things can be thrown down.
func _fence(around: Rect2) -> void:
	var middle := around.get_center()
	for side: float in [-1.0, 1.0]:
		for height: float in [RAIL, RAIL * 0.55]:
			_piece(Vector3(middle.x + side * around.size.x * 0.5, height, middle.y), Vector3(0.06, 0.06, around.size.y + 0.06), 2, "bevel")
			_piece(Vector3(middle.x, height, middle.y + side * around.size.y * 0.5), Vector3(around.size.x - 0.06, 0.06, 0.06), 2, "bevel")
		for step in 4:
			var along := (step / 3.0 - 0.5)
			_piece(Vector3(middle.x + side * around.size.x * 0.5, RAIL * 0.5, middle.y + along * around.size.y), Vector3(0.07, RAIL, 0.07), 2)
			if step in [1, 2]: _piece(Vector3(middle.x + along * around.size.x, RAIL * 0.5, middle.y + side * around.size.y * 0.5), Vector3(0.07, RAIL, 0.07), 2)
		_collider(Vector3(middle.x + side * around.size.x * 0.5, RAIL * 0.5, middle.y), Vector3(0.08, RAIL, around.size.y + 0.08))
		_collider(Vector3(middle.x, RAIL * 0.5, middle.y + side * around.size.y * 0.5), Vector3(around.size.x, RAIL, 0.08))

## A beam under the ceiling, its trolley, and the chain with its hook down in the hatch.
func _hoist(at: Vector2, height: float) -> void:
	var beam := height - 0.2
	for flange: float in [-0.14, 0.14]: _piece(Vector3(at.x, beam + flange, 0), Vector3(0.28, 0.04, footprint.y - 0.5), 2)
	_piece(Vector3(at.x, beam, 0), Vector3(0.05, 0.26, footprint.y - 0.5), 2)
	_piece(Vector3(at.x, beam - 0.36, at.y), Vector3(0.42, 0.34, 0.62), 2, "bevel")
	for side: float in [-1.0, 1.0]: _piece(Vector3(at.x + side * 0.17, beam - 0.08, at.y), Vector3(0.05, 0.34, 0.4), 2)
	var foot := -0.5
	_piece(Vector3(at.x, (beam - 0.5 + foot) * 0.5, at.y), Vector3(0.05, beam - 0.5 - foot, 0.05), 2)
	_piece(Vector3(at.x, foot, at.y), Vector3(0.18, 0.26, 0.14), 2, "bevel")
	_piece(Vector3(at.x, foot - 0.24, at.y), Vector3(0.05, 0.26, 0.05), 2)
	_piece(Vector3(at.x + 0.08, foot - 0.38, at.y), Vector3(0.2, 0.05, 0.05), 2)
	_piece(Vector3(at.x + 0.17, foot - 0.31, at.y), Vector3(0.05, 0.12, 0.05), 2)
