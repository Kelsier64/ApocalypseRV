extends RefCounted
## Seeded furniture rows for the five large bunker room shells.

const Rules := preload("res://world/poi_kit/poi_furniture_placement_rules.gd")
const BED := preload("res://world/poi_kit/furniture/bunker/bunk_bed_graybox.tscn")
const CONSOLE := preload("res://world/poi_kit/furniture/bunker/command_console_graybox.tscn")
const CRATE := preload("res://world/poi_kit/furniture/bunker/cargo_crate.tscn")
const DRUM := preload("res://world/poi_kit/furniture/bunker/barrel.tscn")
const GENERATOR := preload("res://world/poi_kit/furniture/bunker/diesel_generator_graybox.tscn")
const LOCKER := preload("res://world/poi_kit/furniture/bunker/locker_graybox.tscn")
const PUMP := preload("res://world/poi_kit/furniture/bunker/filtration_pump_graybox.tscn")
const RATIONS := preload("res://world/poi_kit/furniture/bunker/ration_stack.tscn")
const SHELF := preload("res://world/poi_kit/furniture/bunker/wall_shelf.tscn")
const SWITCHGEAR := preload("res://world/poi_kit/furniture/bunker/switchgear_graybox.tscn")
const TABLE := preload("res://world/poi_kit/furniture/bunker/utility_table.tscn")

# Each row uses a perimeter bay and faces the central aisle.
const ROWS := {
	&"hall_01": [[CONSOLE], [CONSOLE], [TABLE, TABLE], [SHELF, CRATE]],
	&"hall_02": [[SWITCHGEAR], [GENERATOR], [PUMP, PUMP], [DRUM, DRUM, DRUM]],
	&"hall_03": [[BED, BED], [BED], [TABLE, RATIONS], [LOCKER, LOCKER]],
	&"large_01": [[SHELF], [SHELF], [CRATE, CRATE, CRATE], [DRUM, DRUM, DRUM]],
	&"large_02": [[TABLE, TABLE], [SWITCHGEAR], [CRATE, CRATE]],
}
const CONTACT := 0.02
const PENETRATION := 0.01
const FACING_TOLERANCE := 0.01
const DRUM_GROUP := &"bunker_oil_drum_group"


static func furnish(room: PoiRoom, layout_seed: int, room_id: String) -> void:
	if not ROWS.has(room.room_id): return
	var rng := RandomNumberGenerator.new()
	var key := "bunker-furniture-v1:%d:%s" % [layout_seed, room_id]
	rng.seed = key.sha256_text().substr(0, 15).hex_to_int()
	var geometry := Rules.room_geometry(room)
	var furnishings := room.get_node("Furnishings") as Node3D
	var bays := [Vector2i(-1, -1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(1, 1)]
	for row_index in ROWS[room.room_id].size():
		var models: Array[StaticBody3D] = []
		var placements: Array[PoiFurniturePlacement] = []
		for scene: PackedScene in ROWS[room.room_id][row_index]:
			var model := scene.instantiate() as StaticBody3D
			models.append(model)
			placements.append(Rules.data_for(model))
		var order := bays.duplicate()
		var poses: Array[Transform3D] = []
		while not order.is_empty() and poses.is_empty():
			var bay: Vector2i = order.pop_at(rng.randi_range(0, order.size() - 1))
			poses = _fit_row(geometry, placements, bay, rng)
			if not poses.is_empty(): bays.erase(bay)
		if poses.is_empty():
			for model in models: model.free()
			push_error("Bunker furniture row %d does not fit %s (%s)" % [row_index, room_id, room.room_id])
			continue
		for i in models.size():
			var model := models[i]
			model.name = "Row_%d_%d_%s" % [row_index, i, model.name]
			model.transform = furnishings.transform.affine_inverse() * poses[i]
			if model.scene_file_path == DRUM.resource_path: model.set_meta(DRUM_GROUP, true)
			furnishings.add_child(model)
			geometry.obstacles.append(poses[i] * placements[i].bounds)
			geometry.obstacles.append_array(Rules.reserved_clearance(placements[i], poses[i]))


## The room has at most one generated drum row. Members are returned in row
## order so an encounter can use their transforms or replace a specific drum.
static func oil_drum_group(room: PoiRoom) -> Array[StaticBody3D]:
	var drums: Array[StaticBody3D] = []
	for model in room.get_node("Furnishings").get_children():
		if model.has_meta(DRUM_GROUP) and not model.is_queued_for_deletion():
			drums.append(model)
	return drums


static func _fit_row(geometry: Rules.RoomGeometry, placements: Array[PoiFurniturePlacement],
		bay: Vector2i, rng: RandomNumberGenerator) -> Array[Transform3D]:
	var length := 0.0
	for data in placements: length += data.bounds.size.x + data.row_spacing + 0.10
	var candidates := _row_starts(geometry, bay, Vector3.AXIS_X, length)
	candidates.append_array(_row_starts(geometry, bay, Vector3.AXIS_Z, length))
	while not candidates.is_empty():
		var start: Transform3D = candidates.pop_at(rng.randi_range(0, candidates.size() - 1))
		for setback in [0.46, 0.8, 1.15]:
			var poses := _row_at(geometry, placements, start, setback)
			if not poses.is_empty(): return poses
	return []


static func _row_at(geometry: Rules.RoomGeometry, placements: Array[PoiFurniturePlacement],
		start: Transform3D, setback: float) -> Array[Transform3D]:
	var poses: Array[Transform3D] = []
	var cursor := 0.0
	for data in placements:
		var spacing := (data.row_spacing + 0.10) * 0.5
		# Wall-backed furniture sits just past the thin wall finish.
		var depth := -data.bounds.position.z + (0.015 if Rules.requires_wall(data) else setback)
		var pose := start * Transform3D(Basis.IDENTITY, Vector3(
			cursor + spacing - data.bounds.position.x, -data.bounds.position.y, depth))
		if not Rules.placement_issues(data, pose, geometry, CONTACT, PENETRATION, FACING_TOLERANCE).is_empty():
			return []
		poses.append(pose)
		cursor += data.bounds.size.x + spacing * 2.0
	return poses


static func _row_starts(geometry: Rules.RoomGeometry, bay: Vector2i, axis: int, length: float) -> Array[Transform3D]:
	var side := bay.x if axis == Vector3.AXIS_X else bay.y
	var along_side := bay.y if axis == Vector3.AXIS_X else bay.x
	var wall_half := geometry.footprint.x * 0.5 if axis == Vector3.AXIS_X else geometry.footprint.y * 0.5
	var along_half := geometry.footprint.y * 0.5 if axis == Vector3.AXIS_X else geometry.footprint.x * 0.5
	var tangent := Vector3.AXIS_Z if axis == Vector3.AXIS_X else Vector3.AXIS_X
	var front := Vector3.ZERO
	front[axis] = -side
	var basis := Basis(Vector3.UP.cross(front), Vector3.UP, front)
	var positive := along_side * basis.x[tangent] > 0
	var near_middle := 1.4 if axis == Vector3.AXIS_X else 0.45
	var candidates: Array[Transform3D] = []
	for wall in geometry.walls:
		var outside: float = wall.position[axis] if side < 0 else wall.end[axis]
		if not is_equal_approx(outside, side * wall_half): continue
		if wall.position.y > geometry.floor_y or wall.size[axis] >= minf(wall.size.y, wall.size[tangent]): continue
		var face: float = wall.end[axis] if side < 0 else wall.position[axis]
		var wall_start := minf(basis.x.dot(wall.position), basis.x.dot(wall.end))
		var wall_end := maxf(basis.x.dot(wall.position), basis.x.dot(wall.end))
		var along := maxf(wall_start + 0.15, near_middle if positive else -along_half + 0.45)
		var end := minf(wall_end - 0.15, along_half - 0.45 if positive else -near_middle)
		while along + length <= end:
			var point := Vector3.UP * geometry.floor_y + basis.x * along
			point[axis] = face
			candidates.append(Transform3D(basis, point))
			along += 0.35
	return candidates
