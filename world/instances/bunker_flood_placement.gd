extends RefCounted
## Seeded choice of flooded rooms and of the deep pits hidden in some of them.
## Runs after the generators are placed and before the other hazards.

const Furniture := preload("res://world/instances/bunker_room_furniture.gd")
const Rules := preload("res://world/poi_kit/poi_furniture_placement_rules.gd")
const SETTINGS = BunkerHazard.SETTINGS
const ATTEMPTS := 60


static func furnish(inside: Node3D) -> void:
	for index in range(1, inside.rooms.size()):
		var room: PoiRoom = inside.rooms[index]
		if inside.floor_at(room.global_position) == 0: continue
		if InteriorLayout.definition(inside.layout, index).role != &"ordinary": continue
		if inside.generators.any(func(generator: Node) -> bool: return room.is_ancestor_of(generator)): continue
		var rng := RandomNumberGenerator.new()
		rng.seed = ("bunker-floods:%d:%s" % [inside.layout.seed, room.name]).sha256_text().substr(0, 15).hex_to_int()
		var roomy: bool = minf(room.footprint.x, room.footprint.y) >= SETTINGS.roomy_side
		if rng.randf() >= (SETTINGS.roomy_flood_chance if roomy else SETTINGS.flood_chance): continue
		flood_room(inside, index, rng, roomy and rng.randf() < SETTINGS.pit_chance)


## The pit is left out where none fits.
static func flood_room(inside: Node3D, index: int, rng: RandomNumberGenerator, deep: bool) -> void:
	var room: PoiRoom = inside.rooms[index]
	var found: Array[Rect2] = [Rect2()]
	if deep:
		var place := _find_pit.bind(inside, index, rng, found)
		if place.call().is_empty(): Furniture.make_way(room, place)
	var flood := BunkerFlood.new()
	inside.add_child(flood)
	flood.setup(inside, index, found[0], Rules.room_geometry(room).doorways, rng)
	inside.floods.append(flood)


## Straight floor-level lines between every pair of doors.
static func _door_lines(geometry: Rules.RoomGeometry) -> Array[PackedVector3Array]:
	var lines: Array[PackedVector3Array] = []
	var doors := geometry.doorways
	for i in doors.size():
		for j in range(i + 1, doors.size()):
			var from := doors[i].pose.origin
			var to := doors[j].pose.origin
			lines.append(PackedVector3Array([Vector3(from.x, 0, from.z), Vector3(to.x, 0, to.z)]))
	return lines


## Pits stay off the lanes from each door to the room centre and off the straight
## lines between doors, so walking straight through a flooded room is always safe. Returns the claimed room-space boxes.
static func _find_pit(inside: Node3D, index: int, rng: RandomNumberGenerator, found: Array[Rect2]) -> Array[AABB]:
	var room: PoiRoom = inside.rooms[index]
	var geometry := Rules.room_geometry(room)
	var lanes := Furniture.walking_lanes(room, geometry)
	var markings: Array[AABB] = []
	for part in room.get_node("Visuals").get_children():
		if part is MeshInstance3D and part.mesh != null and part.name != &"Floor1" and not part.is_queued_for_deletion():
			var box: AABB = part.transform * part.get_aabb()
			if box.position.y < 0.05: markings.append(box)
	var lines := _door_lines(geometry)
	var below: Array[AABB] = []
	for other in inside.rooms.size():
		if other == index: continue
		var bounds: AABB = InteriorLayout.definition(inside.layout, other, inside.profile).describe().bounds
		below.append(room.transform.affine_inverse() * inside.rooms[other].transform * bounds)
	for attempt in ATTEMPTS:
		var size := Vector2(rng.randf_range(SETTINGS.pit_side.x, SETTINGS.pit_side.y), rng.randf_range(SETTINGS.pit_side.x, SETTINGS.pit_side.y))
		var reach := (room.footprint - size) * 0.5 - Vector2.ONE * SETTINGS.pit_margin
		if reach.x <= 0.0 or reach.y <= 0.0: continue
		var centre := Vector2(rng.randf_range(-reach.x, reach.x), rng.randf_range(-reach.y, reach.y))
		var pit := Rect2(centre - size * 0.5, size)
		var hole := AABB(Vector3(pit.position.x, -0.1, pit.position.y), Vector3(size.x, 1.0, size.y))
		if lanes.any(func(lane: AABB) -> bool: return lane.intersects(hole)): continue
		var body := hole.grow(Furniture.LANE)
		if lines.any(func(line: PackedVector3Array) -> bool: return body.intersects_segment(line[0], line[1]) != null): continue
		if markings.any(func(box: AABB) -> bool: return box.intersects(hole)): continue
		var walk := pit.grow(SETTINGS.pit_margin)
		var clearance := AABB(Vector3(walk.position.x, 0.03, walk.position.y), Vector3(walk.size.x, 2.0, walk.size.y))
		if geometry.obstacles.any(func(box: AABB) -> bool: return box.intersects(clearance)): continue
		var shaft := AABB(Vector3(pit.position.x, -SETTINGS.pit_depth - 0.3, pit.position.y), Vector3(size.x, SETTINGS.pit_depth, size.y)).grow(0.25)
		if below.any(func(box: AABB) -> bool: return box.intersects(shaft)): continue
		found[0] = pit
		return [clearance]
	return []
