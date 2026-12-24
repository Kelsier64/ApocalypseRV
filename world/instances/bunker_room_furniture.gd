extends RefCounted
## Seeded furniture for bunker rooms: rows along the walls, ranks and islands on the open floor.
## The relay stations' ground floor arranges its own plans with the same rules.

const Rules := preload("res://world/poi_kit/poi_furniture_placement_rules.gd")
const BED := preload("res://world/poi_kit/furniture/bunker/bunk_bed_graybox.tscn")
const BED_BLOCK := preload("res://world/poi_kit/furniture/bunker/bunk_block.tscn")
const BRIEFING := preload("res://world/poi_kit/furniture/bunker/briefing_table.tscn")
const CHAIR := preload("res://world/poi_kit/furniture/bunker/steel_chair.tscn")
const CONSOLE := preload("res://world/poi_kit/furniture/bunker/console_station.tscn")
const COT := preload("res://world/poi_kit/furniture/bunker/medical_cot_graybox.tscn")
const CRATE := preload("res://world/poi_kit/furniture/bunker/cargo_crate.tscn")
const CRATE_STACK := preload("res://world/poi_kit/furniture/bunker/crate_stack.tscn")
const DESK := preload("res://world/poi_kit/furniture/bunker/desk_station.tscn")
const FILTERS := preload("res://world/poi_kit/furniture/bunker/filter_skid.tscn")
const GENERATOR := preload("res://world/poi_kit/furniture/bunker/diesel_generator_graybox.tscn")
const LOCKER := preload("res://world/poi_kit/furniture/bunker/locker_graybox.tscn")
const MESS := preload("res://world/poi_kit/furniture/bunker/mess_table.tscn")
const PUMP := preload("res://world/poi_kit/furniture/bunker/filtration_pump_graybox.tscn")
const RACKS := preload("res://world/poi_kit/furniture/bunker/rack_block.tscn")
const RATIONS := preload("res://world/poi_kit/furniture/bunker/ration_stack.tscn")
const SHELF := preload("res://world/poi_kit/furniture/bunker/wall_shelf.tscn")
const SWITCHGEAR := preload("res://world/poi_kit/furniture/bunker/switchgear_graybox.tscn")
const TABLE := preload("res://world/poi_kit/furniture/bunker/utility_table.tscn")
const WORKBENCH := preload("res://world/poi_kit/furniture/bunker/vice_workbench.tscn")

## "rows" always stand in the room and give it its purpose. "extras" and "islands"
## are drawn in random order until their count is met or nothing else fits.
const ROOMS := {
	&"small_01": {"rows": [[LOCKER]], "extras": [[DESK], [CRATE, CRATE], [SHELF], [LOCKER], [CHAIR], [CRATE_STACK]], "extra_count": Vector2i(2, 3)},
	&"small_02": {"rows": [[SHELF]], "extras": [[SHELF], [CRATE, RATIONS], [CRATE_STACK], [RATIONS, RATIONS], [CRATE], [SHELF, SHELF]], "extra_count": Vector2i(2, 4)},
	&"small_03": {"rows": [[SHELF]], "extras": [[COT], [LOCKER], [TABLE], [SHELF], [CRATE, RATIONS], [CHAIR]], "extra_count": Vector2i(2, 3)},
	&"medium_01": {"rows": [[BED], [BED]], "extras": [[BED], [LOCKER, LOCKER], [LOCKER], [DESK], [RATIONS], [CHAIR], [CRATE]], "extra_count": Vector2i(2, 4)},
	&"medium_02": {"rows": [[COT], [COT]], "extras": [[COT], [SHELF], [LOCKER], [DESK], [TABLE], [CHAIR], [CRATE]], "extra_count": Vector2i(2, 4)},
	&"large_01": {"rows": [[SHELF]], "extras": [[SHELF, SHELF], [CRATE, CRATE, CRATE], [CRATE_STACK], [CRATE_STACK, CRATE], [SHELF]], "extra_count": Vector2i(2, 4),
		"islands": [RACKS, RACKS, RACKS, CRATE_STACK, CRATE_STACK, CRATE_STACK], "island_count": Vector2i(2, 5)},
	&"large_02": {"rows": [[WORKBENCH], [SWITCHGEAR]], "extras": [[TABLE, TABLE], [WORKBENCH], [CRATE, CRATE], [SHELF], [LOCKER], [CRATE_STACK]], "extra_count": Vector2i(1, 3),
		"islands": [DESK, FILTERS, RACKS, CRATE_STACK, CRATE_STACK], "island_count": Vector2i(2, 4)},
	&"hall_01": {"rows": [[CONSOLE], [CONSOLE], [SWITCHGEAR]], "extras": [[CONSOLE], [DESK, DESK], [SHELF, SHELF], [LOCKER, LOCKER], [CRATE_STACK]], "extra_count": Vector2i(3, 5),
		"islands": [BRIEFING, BRIEFING, BRIEFING, DESK, DESK, DESK, DESK, RACKS], "island_count": Vector2i(4, 7)},
	&"hall_02": {"rows": [[SWITCHGEAR], [GENERATOR], [PUMP, PUMP]], "extras": [[SWITCHGEAR, SWITCHGEAR], [WORKBENCH], [CRATE_STACK], [PUMP], [SHELF, SHELF]], "extra_count": Vector2i(2, 3),
		"islands": [FILTERS, FILTERS, FILTERS, FILTERS, RACKS, RACKS, CRATE_STACK, CRATE_STACK], "island_count": Vector2i(4, 7)},
	&"hall_03": {"rows": [[BED, BED], [LOCKER, LOCKER], [BED]], "extras": [[BED], [TABLE, RATIONS], [CRATE_STACK], [LOCKER, LOCKER], [RATIONS, RATIONS], [CRATE, CRATE]], "extra_count": Vector2i(3, 5),
		"islands": [BED_BLOCK, BED_BLOCK, BED_BLOCK, BED_BLOCK, MESS, MESS, MESS, CRATE_STACK], "island_count": Vector2i(2, 6)},
}
const CONTACT := 0.02
const PENETRATION := 0.01
const FACING_TOLERANCE := 0.01
## Pieces that may give way to equipment the floor cannot do without.
const OPTIONAL := &"bunker_optional_furniture"
## Free floor between an island and any solid. The navigation bake can lose up to
## 0.75 m on each side to its agent radius and voxels, so narrower gaps close off.
const ISLAND_GAP := 1.75
## Free floor kept in front of wall rows wherever islands share the room.
const ROW_AISLE := 1.75
## Half width of the walking lanes from each open door to the room centre.
const LANE := 0.95
const ISLAND_ATTEMPTS := 120
## Crates and rations were set down by hand; tall and wall-backed pieces stay square.
const LOOSE := [CRATE, CRATE_STACK, RATIONS, CHAIR]


static func furnish(room: PoiRoom, layout_seed: int, room_id: String) -> void:
	if not ROOMS.has(room.room_id): return
	arrange(room, ROOMS[room.room_id], "bunker-furniture-v2:%d:%s" % [layout_seed, room_id], Rules.room_geometry(room))


## Fill a room from its plan. The caller may add doorways and obstacles to the geometry first.
static func arrange(room: PoiRoom, plan: Dictionary, key: String, geometry: Rules.RoomGeometry) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = key.sha256_text().substr(0, 15).hex_to_int()
	var solids: Array[AABB] = geometry.walls.duplicate()
	var lanes := walking_lanes(room, geometry)
	var aisle := ROW_AISLE if plan.has("islands") or plan.has("ranks") else 0.0
	if plan.has("clusters"): _add_clusters(room, geometry, solids, lanes, plan.clusters, rng)
	for row: Array in plan.rows:
		if not _add_row(room, geometry, solids, lanes, row, rng, aisle):
			push_error("Furniture row does not fit %s (%s)" % [key, room.room_id])
	for rank: Dictionary in plan.get("ranks", []): _add_ranks(room, geometry, solids, lanes, rank, rng)
	var furnishings := room.get_node("Furnishings")
	var required := furnishings.get_child_count()
	if plan.has("islands"):
		_add_islands(room, geometry, solids, lanes, plan.islands, rng.randi_range(plan.island_count.x, plan.island_count.y), rng)
	var wanted := rng.randi_range(plan.extra_count.x, plan.extra_count.y)
	for row: Array in _shuffled(plan.extras, rng):
		if wanted == 0: break
		if _add_row(room, geometry, solids, lanes, row, rng, aisle): wanted -= 1
	for piece in furnishings.get_children().slice(required): piece.set_meta(OPTIONAL, true)


## Retry a placement with the optional pieces out of the way. `place` returns the
## room-space boxes it needs, or nothing. Pieces outside those boxes come back.
static func make_way(room: PoiRoom, place: Callable) -> bool:
	var furnishings := room.get_node("Furnishings") as Node3D
	var optional := furnishings.get_children().filter(func(piece: Node) -> bool: return piece.has_meta(OPTIONAL))
	for piece: Node3D in optional: furnishings.remove_child(piece)
	var claimed: Array[AABB] = place.call()
	for piece: Node3D in optional:
		var box := furnishings.transform * piece.transform * Rules.data_for(piece).bounds
		if claimed.any(func(area: AABB) -> bool: return area.intersects(box)): piece.free()
		else: furnishings.add_child(piece)
	return not claimed.is_empty()


static func _add_row(room: PoiRoom, geometry: Rules.RoomGeometry, solids: Array[AABB], lanes: Array[AABB],
		scenes: Array, rng: RandomNumberGenerator, aisle: float) -> bool:
	var models: Array[StaticBody3D] = []
	var placements: Array[PoiFurniturePlacement] = []
	for scene: PackedScene in scenes:
		models.append(scene.instantiate())
		placements.append(Rules.data_for(models[-1]))
	var length := 0.0
	for data in placements: length += data.bounds.size.x + data.row_spacing + 0.10
	var starts := _row_starts(geometry, length)
	while not starts.is_empty():
		var start: Transform3D = starts.pop_at(rng.randi_range(0, starts.size() - 1))
		for setback: float in [0.05, 0.16, 0.46, 0.8]:
			var poses := _row_at(geometry, placements, scenes, start, setback, rng)
			if poses.is_empty(): continue
			var front := poses[0] * placements[0].bounds
			for i in models.size(): front = front.merge(poses[i] * placements[i].bounds)
			if lanes.any(func(lane: AABB) -> bool: return lane.intersects(front)): continue
			front = front.merge(AABB(front.position + start.basis.z * aisle, front.size)).grow(-CONTACT)
			var standing := solids.slice(geometry.walls.size())
			if aisle > 0.0 and standing.any(func(solid: AABB) -> bool: return solid.intersects(front)): continue
			for i in models.size(): _add(room, geometry, solids, models[i], placements[i], poses[i])
			if aisle > 0.0: geometry.obstacles.append(front)
			return true
	for model in models: model.free()
	return false


static func _add(room: PoiRoom, geometry: Rules.RoomGeometry, solids: Array[AABB], model: StaticBody3D, data: PoiFurniturePlacement, pose: Transform3D) -> void:
	var furnishings := room.get_node("Furnishings") as Node3D
	model.name = "Piece_%02d_%s" % [furnishings.get_child_count(), model.name]
	model.transform = furnishings.transform.affine_inverse() * pose
	furnishings.add_child(model)
	solids.append(pose * data.bounds)
	geometry.obstacles.append(pose * data.bounds)
	geometry.obstacles.append_array(Rules.reserved_clearance(data, pose))


static func _row_at(geometry: Rules.RoomGeometry, placements: Array[PoiFurniturePlacement], scenes: Array,
		start: Transform3D, setback: float, rng: RandomNumberGenerator) -> Array[Transform3D]:
	var poses: Array[Transform3D] = []
	var cursor := 0.0
	for i in placements.size():
		var data := placements[i]
		var spacing := (data.row_spacing + 0.10) * 0.5
		# Wall-backed furniture sits just past the thin wall finish.
		var depth := -data.bounds.position.z + (0.015 if Rules.requires_wall(data) else setback)
		var turn := rng.randf_range(-0.07, 0.07) if scenes[i] in LOOSE else 0.0
		var pose := start * Transform3D(Basis(Vector3.UP, turn), Vector3(
			cursor + spacing - data.bounds.position.x, -data.bounds.position.y, depth))
		if not Rules.placement_issues(data, pose, geometry, CONTACT, PENETRATION, FACING_TOLERANCE).is_empty():
			return []
		poses.append(pose)
		cursor += data.bounds.size.x + spacing * 2.0
	return poses


## Every start along the inner wall faces where a row of this length ends on the same wall.
static func _row_starts(geometry: Rules.RoomGeometry, length: float) -> Array[Transform3D]:
	var starts: Array[Transform3D] = []
	for axis in [Vector3.AXIS_X, Vector3.AXIS_Z]:
		var tangent := Vector3.AXIS_Z if axis == Vector3.AXIS_X else Vector3.AXIS_X
		var boundary := geometry.footprint.x * 0.5 if axis == Vector3.AXIS_X else geometry.footprint.y * 0.5
		for side: float in [-1.0, 1.0]:
			var front := Vector3.ZERO
			front[axis] = -side
			var basis := Basis(Vector3.UP.cross(front), Vector3.UP, front)
			for span: Vector3 in _wall_spans(geometry, axis, tangent, side, boundary):
				var limits := Vector2(span.x, span.y) * basis.x[tangent]
				var along := minf(limits.x, limits.y) + 0.05
				while along + length <= maxf(limits.x, limits.y) - 0.05:
					var point := Vector3.UP * geometry.floor_y + basis.x * along
					point[axis] = span.z
					starts.append(Transform3D(basis, point))
					along += 0.2
	return starts


## Continuous wall faces as (from, to, face). Sealed doorways join their neighbours.
static func _wall_spans(geometry: Rules.RoomGeometry, axis: int, tangent: int, side: float, boundary: float) -> Array[Vector3]:
	var pieces: Array[Vector3] = []
	for wall in geometry.walls:
		var outside: float = wall.position[axis] if side < 0 else wall.end[axis]
		if absf(outside - side * boundary) > 0.001: continue
		if wall.position.y > geometry.floor_y or wall.size[axis] >= minf(wall.size.y, wall.size[tangent]): continue
		pieces.append(Vector3(wall.position[tangent], wall.end[tangent], wall.end[axis] if side < 0 else wall.position[axis]))
	pieces.sort()
	var spans: Array[Vector3] = []
	for piece in pieces:
		if not spans.is_empty() and piece.x <= spans[-1].y + 0.01 and is_equal_approx(piece.z, spans[-1].z):
			spans[-1].y = maxf(spans[-1].y, piece.y)
		else: spans.append(piece)
	return spans


## Parallel ranks of one piece across the open floor, with an aisle around every run.
## "run" is the longest unbroken line. "side_by_side" lines the pieces up by their
## long sides with "spacing" between them, like the beds of a ward.
static func _add_ranks(room: PoiRoom, geometry: Rules.RoomGeometry, solids: Array[AABB], lanes: Array[AABB], rank: Dictionary, rng: RandomNumberGenerator) -> void:
	var sample := (rank.scene as PackedScene).instantiate() as StaticBody3D
	var data := Rules.data_for(sample)
	sample.free()
	var wanted := rng.randi_range(rank.count.x, rank.count.y)
	var turn := rng.randi_range(0, 1) * PI / 2.0
	var mirror := Vector2(1 if rng.randf() < 0.5 else -1, 1 if rng.randf() < 0.5 else -1)
	var poses := _rank_poses(room, geometry, solids, lanes, rank, data, turn, mirror)
	if poses.size() < wanted:
		var other := _rank_poses(room, geometry, solids, lanes, rank, data, PI / 2.0 - turn, mirror)
		if other.size() > poses.size(): poses = other
	# Pieces missing from a full floor leave holes in the ranks.
	while poses.size() > wanted: poses.remove_at(rng.randi_range(0, poses.size() - 1))
	for pose in poses: _add(room, geometry, solids, rank.scene.instantiate(), data, pose)


static func _rank_poses(room: PoiRoom, geometry: Rules.RoomGeometry, solids: Array[AABB], lanes: Array[AABB],
		rank: Dictionary, data: PoiFurniturePlacement, turn: float, mirror: Vector2) -> Array[Transform3D]:
	var basis := Basis(Vector3.UP, turn)
	var beside: bool = rank.get("side_by_side", false)
	var size := Vector2(data.bounds.size.z, data.bounds.size.x) if beside else Vector2(data.bounds.size.x, data.bounds.size.z)
	var along := basis.z if beside else basis.x
	var across := basis.x if beside else basis.z
	# Beside each other, pieces look out over their neighbours and keep their front free.
	var spacing: float = rank.get("spacing", (maxf(data.front_clearance, data.row_spacing) if beside else data.row_spacing) + 0.10)
	var half := Vector3(room.footprint.x, 0, room.footprint.y) * 0.5 - Vector3(1, 0, 1) * (0.24 + ISLAND_GAP)
	var reach := Vector2(absf(along.dot(half)), absf(across.dot(half))) - size * 0.5
	var centre := data.bounds.get_center() * Vector3(1, 0, 1)
	var poses: Array[Transform3D] = []
	var boxes: Array[AABB] = []
	var v := -reach.y
	while v <= reach.y:
		var line := poses.size()
		var run := 0
		var u := -reach.x
		while u <= reach.x:
			var pose := Transform3D(basis, along * u * mirror.x + across * v * mirror.y + Vector3.UP * geometry.floor_y - basis * centre)
			var box := pose * data.bounds
			var others := boxes.slice(0, -1) if run > 0 else boxes
			if _stands_clear(box, solids, lanes, others) and Rules.placement_issues(data, pose, geometry, CONTACT, PENETRATION, FACING_TOLERANCE).is_empty():
				poses.append(pose)
				boxes.append(box)
				run += 1
				u += size.x + (spacing if run < rank.run else ISLAND_GAP)
				run %= int(rank.run)
			else:
				run = 0
				u += 0.25
		v += size.y + ISLAND_GAP if poses.size() > line else 0.25
	return poses


## Groups gathered around the free-standing piers, each piece with its back to one face.
## Every array in "clusters" is drawn in random order and gives each pier one piece.
static func _add_clusters(room: PoiRoom, geometry: Rules.RoomGeometry, solids: Array[AABB], lanes: Array[AABB], pools: Array, rng: RandomNumberGenerator) -> void:
	var inner := AABB(Vector3(-room.footprint.x * 0.5 + 1, geometry.floor_y, -room.footprint.y * 0.5 + 1), Vector3(room.footprint.x - 2, 1, room.footprint.y - 2))
	var piers := geometry.walls.filter(func(wall: AABB) -> bool:
		return wall.size.y > 1.0 and maxf(wall.size.x, wall.size.z) < 1.5 and inner.has_point(wall.get_center() * Vector3(1, 0, 1) + Vector3.UP * (geometry.floor_y + 0.5)))
	for pier: AABB in piers:
		var others := solids.filter(func(solid: AABB) -> bool: return solid != pier)
		var sides := _shuffled([0, 1, 2, 3], rng)
		for pool: Array in pools:
			var placed := false
			for scene: PackedScene in _shuffled(pool, rng):
				var model := scene.instantiate() as StaticBody3D
				var data := Rules.data_for(model)
				for side: int in sides:
					var basis := Basis(Vector3.UP, side * PI / 2.0)
					var reach := absf(basis.z.dot(pier.size)) * 0.5
					var play := maxf(data.bounds.size.x * 0.5 - 0.3, 0.0)
					for attempt in 6:
						var at := pier.get_center() + basis.z * (reach + 0.05 - data.bounds.position.z) + basis.x * (rng.randf_range(-play, play) - data.bounds.get_center().x)
						at.y = geometry.floor_y
						var pose := Transform3D(basis, at)
						if not _stands_clear(pose * data.bounds, others, lanes): continue
						if not Rules.placement_issues(data, pose, geometry, CONTACT, PENETRATION, FACING_TOLERANCE).is_empty(): continue
						_add(room, geometry, solids, model, data, pose)
						placed = true
						break
					if placed:
						sides.erase(side)
						break
				if placed: break
				model.free()


## Whether an island leaves the lanes and a walkable gap to every other solid.
static func _stands_clear(box: AABB, solids: Array[AABB], lanes: Array[AABB], others: Array[AABB] = []) -> bool:
	if lanes.any(func(lane: AABB) -> bool: return lane.intersects(box)): return false
	var wide := AABB(box.position - Vector3(ISLAND_GAP, -0.1, ISLAND_GAP), box.size + Vector3(ISLAND_GAP * 2.0, -0.1, ISLAND_GAP * 2.0))
	return not solids.any(func(solid: AABB) -> bool: return solid.intersects(wide)) \
		and not others.any(func(solid: AABB) -> bool: return solid.intersects(wide))


static func _add_islands(room: PoiRoom, geometry: Rules.RoomGeometry, solids: Array[AABB], lanes: Array[AABB], pool: Array, wanted: int, rng: RandomNumberGenerator) -> void:
	for scene: PackedScene in _shuffled(pool, rng):
		if wanted == 0: return
		var model := scene.instantiate() as StaticBody3D
		var data := Rules.data_for(model)
		var placed := false
		for attempt in ISLAND_ATTEMPTS:
			var turn := rng.randi_range(0, 3) * PI / 2.0
			var reach := room.footprint * 0.5 - Vector2.ONE * (0.24 + ISLAND_GAP)
			var pose := Transform3D(Basis(Vector3.UP, turn), Vector3(rng.randf_range(-reach.x, reach.x), geometry.floor_y, rng.randf_range(-reach.y, reach.y)))
			if not _stands_clear(pose * data.bounds, solids, lanes): continue
			if not Rules.placement_issues(data, pose, geometry, CONTACT, PENETRATION, FACING_TOLERANCE).is_empty(): continue
			_add(room, geometry, solids, model, data, pose)
			placed = true
			break
		if placed: wanted -= 1
		else: model.free()


## Straight lanes from every open door to the room centre, where navigation is anchored.
static func walking_lanes(room: PoiRoom, geometry: Rules.RoomGeometry) -> Array[AABB]:
	var centre := (room.get_node("Walkway").get_child(0) as Marker3D).position
	centre.y = geometry.floor_y
	var lanes: Array[AABB] = [AABB(centre, Vector3.UP).grow(LANE)]
	for door in geometry.doorways:
		var inward := door.pose.basis.z
		var turn := door.pose.origin + inward * inward.dot(centre - door.pose.origin)
		for leg: Array in [[door.pose.origin, turn], [turn, centre]]:
			lanes.append(AABB(leg[0], Vector3.UP).expand(leg[1]).grow(LANE))
	return lanes


static func _shuffled(values: Array, rng: RandomNumberGenerator) -> Array:
	var result := values.duplicate()
	for i in range(result.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var value: Variant = result[i]
		result[i] = result[j]
		result[j] = value
	return result
