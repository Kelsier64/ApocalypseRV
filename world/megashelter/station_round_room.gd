extends "res://world/megashelter/station_room.gd"
## A round room inside a drum of a silo. Its doors stand on the axes, where the wall is
## flat for their width. Furniture keeps to the square inside the circle, so a way is left
## along the wall. The silo nobody filled is one deep room with galleries round its wall.
const Furniture := preload("res://world/instances/bunker_room_furniture.gd")
const Rules := preload("res://world/poi_kit/poi_furniture_placement_rules.gd")
const DOOR_WALL := 1.7 ## Half the width of the flat wall at a door.
const ARC := 4 ## Pieces of wall between two axes.
const GALLERY := 2.5
const LINING := 0.24 ## Of the wall, as in the other rooms.
const HOOP := 3.25 ## Steel bands run round the wall this high over every floor.
var radius := 8.0
var galleries: Array[float] = [] ## Their floors over this one.
var _walls: Array[Vector2] = [] ## (direction, half its angle) of every piece of the wall.

func assemble(room: Dictionary, size_class: String) -> void:
	data = room
	radius = room.round
	room_id = StringName(str(room.purpose) + size_class)
	function_id = str(room.purpose)
	footprint = Vector2.ONE * floorf(radius * sqrt(2.0))
	clear_height = room.clear
	for door: Dictionary in room.doors:
		if door.up > 0.0 and door.up not in galleries: galleries.append(door.up)
	var axis := atan(DOOR_WALL / radius)
	var step := (PI * 0.5 - axis * 2.0) / ARC
	for side in 4:
		_walls.append(Vector2(side * PI * 0.5, axis))
		for part in ARC: _walls.append(Vector2(side * PI * 0.5 + axis + (part + 0.5) * step, step * 0.5))
	_build()

func _pose(direction: float, y := 0.0) -> Transform3D:
	var basis := Basis(Vector3.UP, -direction)
	return Transform3D(basis, basis * Vector3(0, 0, -radius) + Vector3(0, y, 0))

func _build() -> void:
	if _built: return
	_built = true
	_prepare_room()
	_disc(_batches[0], 0.0, 0.25)
	_disc_collider(-0.125, 0.25)
	var ceiling := MeshInstance3D.new()
	ceiling.name = "CeilingSlab"
	var batch := MegashelterKit.Batch.new()
	batch.set_appearance(str(room_id).hash(), clear_height)
	_disc(batch, 0.125, 0.25)
	ceiling.mesh = batch.mesh()
	ceiling.position.y = clear_height + 0.125
	ceiling.material_override = _material(0)
	_room_visuals.add_child(ceiling)
	_disc_collider(clear_height + 0.125, 0.25)
	for wall in _walls:
		var side := roundi(wall.x / (PI * 0.5)) if is_zero_approx(fposmod(wall.x + 0.01, PI * 0.5) - 0.01) else -1
		_panel(wall, side)
	for y in galleries: _gallery(y)
	if function_id == "bin": _bin_lamps()
	else: _ceiling_services()
	_finish_batches()
	var anchor := Marker3D.new()
	anchor.name = "Anchor"
	get_node("Walkway").add_child(anchor)
	_batches.clear()

## Doorways by height: several storeys can open off one wall of a deep room.
func _openings(side: int) -> Array[Rect2]:
	var result: Array[Rect2] = []
	for door: Dictionary in data.doors:
		if door.side == side: result.append(Rect2(-StationLayout.DOOR.x * 0.5, door.up, StationLayout.DOOR.x, StationLayout.DOOR.y))
	result.sort_custom(func(a: Rect2, b: Rect2) -> bool: return a.position.y < b.position.y)
	return result

func _panel(wall: Vector2, side: int) -> void:
	var pose := _pose(wall.x)
	var half := radius * tan(wall.y)
	var tall := clear_height + (0.75 if data.torn else 0.0) # In a break nothing else closes the gap to the next floor.
	var doors: Array[Rect2] = []
	if side >= 0: doors = _openings(side)
	var faces: Array[Rect2] = []
	if doors.is_empty(): faces.append(Rect2(-half, 0, half * 2.0, tall))
	else:
		var wide := StationLayout.DOOR.x * 0.5
		for x: float in [-half, wide]: faces.append(Rect2(x, 0, half - wide, tall))
		var y := 0.0
		for door in doors:
			if door.position.y > y: faces.append(Rect2(-wide, y, wide * 2.0, door.position.y - y))
			y = door.end.y
		faces.append(Rect2(-wide, y, wide * 2.0, tall - y))
	for face in faces:
		_wall_finish(pose, face, Rect2())
		_collider(pose * Vector3(face.get_center().x, face.get_center().y, 0.12), Vector3(face.size.x, face.size.y, 0.24), pose.basis)
	for index in doors.size():
		if doors[index].position.y == 0.0: _frame(pose, doors[index], side, "")
		else: _steel_frame(_pose(wall.x, doors[index].position.y), doors[index].size)
	var level := 0.0
	while level + HOOP < clear_height:
		if not doors.any(func(door: Rect2) -> bool: return absf(door.position.y - level) < 0.1): _piece_local(pose, Vector3(0, level + HOOP, 0.27), Vector3(half * 2.0 - 0.04, 0.13, 0.07), 2)
		level += StationLayout.RISE

func _steel_frame(pose: Transform3D, size: Vector2) -> void:
	for x: float in [-size.x * 0.5 - 0.07, size.x * 0.5 + 0.07]: _piece_local(pose, Vector3(x, size.y * 0.5, 0.2), Vector3(0.16, size.y + 0.1, 0.34), 2)
	_piece_local(pose, Vector3(0, size.y + 0.08, 0.2), Vector3(size.x + 0.32, 0.17, 0.34), 2)

## The polygon of the walls, with its upper side at this height.
func _disc(batch: MegashelterKit.Batch, top: float, thick: float) -> void:
	var points: Array[Vector3] = []
	for wall in _walls: points.append(_pose(wall.x - wall.y) .basis * Vector3(0, 0, -radius / cos(wall.y)))
	batch._face(Transform3D.IDENTITY, Vector3(0, top, 0), points, Vector3.UP, 0.9)
	batch._face(Transform3D.IDENTITY, Vector3(0, top - thick, 0), points, Vector3.DOWN, 0.9)

## Level boxes, so a break can take parts of them.
func _disc_collider(y: float, thick: float) -> void:
	var r := roundi(radius)
	for row in range(-r, r, 1 if data.torn else 2):
		var deep := 1.0 if data.torn else 2.0
		var near := maxf(float(row), -row - deep)
		var half := sqrt(maxf(radius * radius - near * near, 0.1))
		_collider(Vector3(0, y, row + deep * 0.5), Vector3(half * 2.0, thick, deep))

func _gallery(y: float) -> void:
	var inner := radius - GALLERY
	for wall in _walls:
		var pose := _pose(wall.x, y)
		var out := radius * tan(wall.y)
		var near := inner * tan(wall.y)
		for side: float in [0.0, -0.24]:
			var shape: Array[Vector3] = [Vector3(-out, side, 0), Vector3(out, side, 0), Vector3(near, side, GALLERY), Vector3(-near, side, GALLERY)]
			_batches[0]._face(pose, Vector3.ZERO, shape, Vector3.UP if side == 0.0 else Vector3.DOWN, 0.9)
		_piece_local(pose, Vector3(0, -0.13, GALLERY + 0.03), Vector3(near * 2.0 + 0.05, 0.3, 0.08), 2)
		_collider(pose * Vector3(0, -0.12, GALLERY * 0.5), Vector3(out * 2.0, 0.24, GALLERY), pose.basis)
		_append_pieces(pose, StairPieces.balustrade(Vector3(-near, 0, GALLERY - 0.08), Vector3(near, 0, GALLERY - 0.08)))
		_collider(pose * Vector3(0, 0.54, GALLERY - 0.08), Vector3(near * 2.0, 0.95, 0.085), pose.basis)
		# A strut under every joint carries it.
		var strut := _pose(wall.x - wall.y, y)
		_append_pieces(strut, [{"center": Vector3(0, -0.85, 1.05), "size": Vector3(0.12, 2.2, 0.14), "material": 2, "shade": 0.85, "shape": "box", "basis": Basis(Vector3.RIGHT, 1.0)}] as Array[Dictionary])

func _bin_lamps() -> void:
	var index := 0
	for y: float in [0.0] + galleries:
		for direction: float in [PI * 0.25, PI * 1.25]:
			var at := _pose(direction, y + 3.05) * Vector3(0, 0, 0.75)
			_piece(at, Vector3(1.7, 0.14, 0.42), 2)
			_append_pieces(_pose(direction, y + 3.05), [{"center": Vector3(0, 0.05, 0.4), "size": Vector3(0.08, 0.08, 0.8), "material": 2, "shade": 0.85, "shape": "box", "basis": Basis.IDENTITY}] as Array[Dictionary])
			_tube_light(at, index)
			index += 1

## Ranks fill the middle as in any room, the rest stands with its back to the curved wall.
func furnish(set_of: Dictionary, key: String, geometry: Rules.RoomGeometry) -> void:
	var outline := footprint
	geometry.walls.clear() # Turned pieces of wall fill far too large boxes.
	geometry.obstacles.assign(fittings)
	footprint = Vector2.ONE * radius * 1.6
	geometry.footprint = footprint
	for door in geometry.doorways:
		if door.id == "steel": geometry.obstacles.append(door.pose * door.volume(0.0))
	var middle := set_of.duplicate()
	middle.rows = []
	middle.extras = []
	middle.extra_count = Vector2i.ZERO
	Furniture.arrange(self, middle, key, geometry)
	footprint = outline
	geometry.footprint = outline
	var rng := RandomNumberGenerator.new()
	rng.seed = ("wall:" + key).hash()
	var lanes := Furniture.walking_lanes(self, geometry)
	var wanted: int = rng.randi_range(set_of.extra_count.x, set_of.extra_count.y) + set_of.rows.size()
	for row: Array in set_of.rows + Furniture._shuffled(set_of.extras, rng):
		if wanted == 0: break
		if _along_wall(row, rng, geometry, lanes): wanted -= 1

func _along_wall(row: Array, rng: RandomNumberGenerator, geometry: Rules.RoomGeometry, lanes: Array[AABB]) -> bool:
	for turn: int in Furniture._shuffled(range(0, 360, 6), rng):
		var direction := deg_to_rad(turn)
		var models: Array[StaticBody3D] = []
		var poses: Array[Transform3D] = []
		for scene: PackedScene in row:
			var model := scene.instantiate() as StaticBody3D
			var data := Rules.data_for(model)
			models.append(model)
			var half := data.bounds.size.x * 0.5 + 0.06
			var back := sqrt(pow(radius - LINING - 0.05, 2) - half * half)
			var step := atan(half / (back - data.bounds.size.z))
			direction += step
			var basis := Basis(Vector3.UP, -direction)
			poses.append(Transform3D(basis, basis * Vector3(-data.bounds.get_center().x, -data.bounds.position.y, -back - data.bounds.position.z)))
			direction += step + data.row_spacing * 0.5 / back
		var fits := true
		for index in models.size():
			var data := Rules.data_for(models[index])
			var box := poses[index] * data.bounds
			if lanes.any(func(lane: AABB) -> bool: return lane.intersects(box)) or geometry.obstacles.any(func(other: AABB) -> bool: return other.intersects(box)) \
				or geometry.doorways.any(func(door: Rules.Doorway) -> bool: return (door.pose * door.volume(0.0)).intersects(box)): fits = false
		if fits:
			for index in models.size(): Furniture._add(self, geometry, [] as Array[AABB], models[index], Rules.data_for(models[index]), poses[index])
			return true
		for model in models: model.free()
	return false

## The deep room has no duct, so its horn hangs on the wall over the highest gallery.
func duct_face() -> Transform3D:
	if function_id != "bin": return super()
	return _pose(PI * 0.75, (galleries.max() if not galleries.is_empty() else 0.0) + 2.9).translated_local(Vector3(0, 0, 0.26))

func _doorways() -> Array[AABB]:
	var result: Array[AABB] = []
	for side in 4:
		for door in _openings(side): result.append(_pose(side * PI * 0.5) * AABB(Vector3(door.position.x - 0.1, door.position.y, -0.1), Vector3(door.size.x + 0.2, door.size.y, 1.2)))
	return result
