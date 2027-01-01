extends "res://world/megashelter/megashelter_room.gd"
## One room of a relay station in the streamed world: the shelter's own walls,
## ceiling and fittings on a rectangle the shell leaves free.
const INDOOR := preload("res://world/megashelter/station_surface.gdshader")
const TORN := preload("res://world/megashelter/station_torn_surface.gdshader")
const LAMP_PITCH := 9.0
const HANG := 4.3 ## Lamps of a tall hall hang this high.
var data: Dictionary
var _leaves := {} ## Materials of the doors, which stay whole in a torn room.

func assemble(room: Dictionary, size_class: String) -> void:
	data = room
	room_id = StringName(str(room.purpose) + size_class)
	function_id = {"reception": "porch"}.get(str(room.purpose), str(room.purpose))
	footprint = Vector2(room.rect.size)
	clear_height = room.clear
	_build()

## Takes away what the bites took from a room `at` this place in the building. Floors
## keep the edge that MegashelterBreaks draws.
func tear(bites: Array[Dictionary], at: Vector3, level: int) -> void:
	for material: ShaderMaterial in _materials.values():
		if material.shader == FINISH: continue
		material.shader = TORN
		var places := PackedVector3Array()
		var sizes := PackedVector3Array()
		var floors := PackedFloat32Array()
		for bite in bites:
			places.append(bite.at)
			sizes.append(bite.size)
			# Rooms are placed under the lift of the floors. The walls go, the lowest floor stays.
			floors.append(bite.get("floor", MegashelterRuin.WHOLE) - StationLayout.LIFT + 0.005)
		places.resize(3)
		sizes.resize(3)
		floors.resize(3)
		material.set_shader_parameter("bite_count", bites.size())
		material.set_shader_parameter("bite_at", places)
		material.set_shader_parameter("bite_size", sizes)
		material.set_shader_parameter("bite_floor", floors)
		material.set_shader_parameter("bite_origin", at)
	var ceiling: MeshInstance3D = _room_visuals.get_node("CeilingSlab")
	ceiling.material_override = ceiling.material_override.duplicate()
	ceiling.material_override.set_shader_parameter("bite_origin", at + ceiling.position)
	for visual: GeometryInstance3D in _room_visuals.find_children("*", "GeometryInstance3D", true, false):
		if visual.material_override is ShaderMaterial and visual.material_override.shader != FINISH: continue
		visual.free() # Lamps and stencilled trim went with the power and the ceiling.
	for light in _room_visuals.find_children("*", "Light3D", true, false): light.free()
	for shape: CollisionShape3D in _room_collision.get_children():
		if shape.shape is BoxShape3D and absf(shape.basis.y.y) > 0.999: _break_collider(shape, bites, at, level)
	for piece: Node3D in _furnishings.get_children():
		if MegashelterRuin.distance(bites, at + piece.position + Vector3.UP * 0.5) < 0.16: piece.free()

func _break_collider(shape: CollisionShape3D, bites: Array[Dictionary], at: Vector3, level: int) -> void:
	var box := shape.transform * AABB(shape.shape.size * -0.5, shape.shape.size)
	if MegashelterRuin.reach(bites, AABB(box.position + at, box.size)) > 1.0 + MegashelterRuin.ROUGH: return
	var pose := shape.transform
	box = AABB(shape.shape.size * -0.5, shape.shape.size) # Its own axes: the walls of a round room stand at any angle.
	var flat := box.size.y < 0.6
	var along := 0 if box.size.x >= box.size.z else 2
	var across := 2 - along if flat else 1
	var counts := Vector2i(maxi(1, roundi(box.size[along])), maxi(1, roundi(box.size[across])))
	var step := Vector2(box.size[along] / counts.x, box.size[across] / counts.y)
	for row in counts.y:
		var from := -1
		for column in counts.x + 1:
			var kept := false
			if column < counts.x:
				var middle := box.get_center()
				middle[along] = box.position[along] + (column + 0.5) * step.x
				middle[across] = box.position[across] + (row + 0.5) * step.y
				middle = pose * middle
				kept = MegashelterRuin.distance(bites, at + middle, float(level) if flat and middle.y < 1.0 else 0.0) + (MegashelterBreaks.FLOOR_KEEP if flat else 0.0) > 0.0
			if kept and from < 0: from = column
			elif not kept and from >= 0:
				var part := box
				part.position[along] += from * step.x
				part.size[along] = (column - from) * step.x
				part.position[across] += row * step.y
				part.size[across] = step.y
				_collider(pose * part.get_center(), part.size, pose.basis)
				from = -1
	shape.free()

## The steel door to the underground, as an opening in this wall. The wall stays whole behind it.
func _steel(side: int) -> Array[Rect2]:
	if not data.has("steel") or data.steel.side != side: return []
	return [Rect2(data.steel.at - StationLayout.STEEL_DOOR.x * 0.5, 0, StationLayout.STEEL_DOOR.x, StationLayout.STEEL_DOOR.y)]

func _openings(side: int) -> Array[Rect2]:
	var result: Array[Rect2] = []
	for door: Dictionary in data.doors:
		if door.side != side: continue
		var size: Vector2 = door.get("size", StationLayout.DOOR)
		result.append(Rect2(door.at - size.x * 0.5, 0, size.x, size.y))
	result.sort_custom(func(a: Rect2, b: Rect2) -> bool: return a.position.x < b.position.x)
	return result

## Fixed fittings leave the doorways and the way in front of them free.
func _fits(box: AABB) -> bool:
	var half := footprint * 0.5
	if not AABB(Vector3(-half.x, -0.1, -half.y), Vector3(footprint.x, clear_height + 0.2, footprint.y)).encloses(box): return false
	return not _doorways().any(func(way: AABB) -> bool: return way.intersects(box))

func _doorways() -> Array[AABB]:
	var result: Array[AABB] = []
	for side in 4:
		var turn := Basis(Vector3.UP, -PI * 0.5 * side)
		var away := (footprint.y if side % 2 == 0 else footprint.x) * 0.5
		for door in _openings(side) + _steel(side):
			result.append(Transform3D(turn, turn * Vector3(0, 0, -away)) * AABB(Vector3(door.position.x - 0.15, 0, -0.1), Vector3(door.size.x + 0.3, door.size.y, 2.0)))
	return result

func _bays(from_corner: float, pitch: float, side: int) -> Array[float]:
	var deep := 3.0 if side == 1 else 1.3
	var x := footprint.x * 0.5 - deep if side == 1 else -footprint.x * 0.5
	var bays := super(from_corner, pitch, side)
	return bays.filter(func(z: float) -> bool: return _fits(AABB(Vector3(x, 0.1, z - 0.5), Vector3(deep, 1.0, 1.0)).intersection(AABB(Vector3(-50, 0, -footprint.y * 0.5), Vector3(100, 2, footprint.y)))))

func _append_pieces(pose: Transform3D, pieces: Array[Dictionary]) -> void:
	var bounds := AABB()
	for piece in pieces:
		var box: AABB = pose * Transform3D(piece.basis, piece.center) * AABB(piece.size * -0.5, piece.size)
		bounds = box if bounds.size == Vector3.ZERO else bounds.merge(box)
	if not _doorways().any(func(way: AABB) -> bool: return way.intersects(bounds)): super(pose, pieces)

## The broken patch sits near one end of a wall, so a doorway there keeps it away.
func _damaged_side(side: int) -> bool:
	if not super(side): return false
	var span := footprint.x if side % 2 == 0 else footprint.y
	return not (_openings(side) + _steel(side)).any(func(door: Rect2) -> bool: return door.position.x < -span * 0.5 + 4.9 or door.end.x > span * 0.5 - 2.7)

func _detail_wall(pose: Transform3D, span: float, side: int) -> void:
	if (_openings(side) + _steel(side)).any(func(door: Rect2) -> bool: return door.position.x < -span * 0.5 + 3.4): return
	super(pose, span, side)

func _lamp_positions() -> Array[Vector3]:
	var result: Array[Vector3] = []
	var across := maxi(1, roundi(footprint.x / LAMP_PITCH))
	var along := maxi(1, roundi(footprint.y / LAMP_PITCH))
	for x in across:
		for z in along: result.append(Vector3(((x + 0.5) / across - 0.5) * footprint.x, minf(clear_height - 0.27, HANG), ((z + 0.5) / along - 0.5) * footprint.y))
	return result

func _ceiling_services() -> void:
	super()
	if clear_height < HANG + 0.5: return
	for at in _lamp_positions():
		for x: float in [-0.65, 0.65]: _piece(Vector3(at.x + x, (at.y + clear_height) * 0.5, at.z), Vector3(0.03, clear_height - at.y, 0.03), 2)

## A leaf has a frame of its own, so the bites of a torn room would fall anywhere on it.
func leaf_material(index: int) -> Material:
	if not data.get("torn", false): return _material(index)
	if not _leaves.has(index):
		_leaves[index] = _material(index).duplicate()
		_leaves[index].shader = SURFACE
	return _leaves[index]

## Doors to daylight lie in the outdoor fog as long as they are seen from outside.
func face_weather(outside: bool) -> void:
	for material: ShaderMaterial in _leaves.values(): material.shader = SURFACE if outside else INDOOR

func _material(index: int) -> Material:
	var made := not _materials.has(index)
	var material: ShaderMaterial = super(index)
	if made and index < 3: material.shader = INDOOR
	return material
