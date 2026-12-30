extends RefCounted
## Initial poses against the baked interior. Track new occupancies before the
## physics server has synchronized actors added during the same build.

const Furniture := preload("res://world/poi_kit/poi_furniture_placement_rules.gd")
const CONTACT_GAP := 0.002
## Loose items sit this far from the wall or furniture they were left against.
const LEAN_GAP := Vector2(0.05, 0.22)
const FLOOR_ATTEMPTS := 48
## Upright hand items more slender than this lie on their side.
const SLENDER := 1.8

var inside: Node3D
var rng: RandomNumberGenerator
var map: RID
var space: PhysicsDirectSpaceState3D
var start: Vector3
var occupied: Array[AABB] = []


func _init(interior: Node3D, positions: RandomNumberGenerator) -> void:
	inside = interior
	rng = positions
	map = interior.navigation.get_navigation_map()
	space = interior.get_world_3d().direct_space_state
	start = interior.navigation_anchor(0)
	for hazard: BunkerHazard in interior.hazards:
		if hazard.kind == BunkerHazard.Kind.COLLAPSE: continue
		var room := hazard.get_parent() as PoiRoom
		occupied.append(room.global_transform * hazard.bypass_box(hazard.transform))
		occupied.append(hazard.global_transform * hazard.exposure)
	for flood: BunkerFlood in interior.floods:
		if flood.pit.has_area(): occupied.append(flood.global_transform * flood.pit_clearance(0.3))


func item_pose(index: int, item: Item, furniture_allowed: bool) -> Variant:
	var room: PoiRoom = inside.rooms[index]
	var rest := resting_basis(item)
	var bounds := Transform3D(rest, Vector3.ZERO) * item.get_placement_bounds()
	# Keep the authored horizontal anchor and use collision for vertical contact.
	var anchor := rest * item.get_floor_placement_origin()
	anchor.y = bounds.position.y
	var flood: BunkerFlood = inside.flood_in(index)
	var waterline: float = flood.SETTINGS.flood_depth if flood != null else 0.0
	if furniture_allowed:
		var slots := Furniture.loot_slots(room)
		while not slots.is_empty():
			var slot: Furniture.LootSlot = slots.pop_at(rng.randi_range(0, slots.size() - 1))
			if flood != null and slot.pose.origin.y <= waterline: continue
			var surface := room.global_transform * slot.pose
			var support := _support_height(surface.origin, slot.furniture)
			if not is_finite(support): continue
			surface.origin.y = support
			var pose := _slot_pose(surface, slot.max_size, bounds, anchor)
			if not pose.is_finite(): continue
			var data := Furniture.data_for(slot.furniture)
			var front := slot.furniture.global_basis * data.front
			var approach := surface.origin + front * (data.bounds.size.z / 2 + 0.55)
			approach.y = room.global_position.y
			if _clear(pose, bounds) and can_approach(approach, 0.55):
				return pose * Transform3D(rest, Vector3.ZERO)
	# Loot lying in murky water has to show above it.
	if flood != null and bounds.size.y < waterline * 2.5: return null
	var leaning: Variant = _leaning_pose(index, bounds, anchor)
	if leaning == null: leaning = floor_pose(index, bounds, anchor, false)
	return null if leaning == null else leaning * Transform3D(rest, Vector3.ZERO)


## A flashlight or bottle-shaped tool left behind lies on its side.
static func resting_basis(item: Item) -> Basis:
	var size := item.get_placement_bounds().size
	var large := item.definition.is_large if item.definition != null else item.is_large
	if large or size.y < maxf(size.x, size.z) * SLENDER: return Basis.IDENTITY
	return Basis(Vector3.BACK, PI / 2.0)


## Turn and shift an item inside its slot, falling back to a square fit.
func _slot_pose(surface: Transform3D, room_for: Vector3, bounds: AABB, anchor: Vector3) -> Transform3D:
	for angle: float in [rng.randf_range(-PI, PI), rng.randf_range(-0.3, 0.3), 0.0, PI / 2.0]:
		var turned := Transform3D(Basis(Vector3.UP, angle), Vector3.ZERO)
		var box := turned * AABB(bounds.position - anchor, bounds.size)
		var slack := room_for - box.size
		if slack.x < 0.0 or slack.y < 0.0 or slack.z < 0.0: continue
		var centre := box.get_center()
		turned.origin = Vector3(rng.randf_range(-0.5, 0.5) * slack.x - centre.x, 0, rng.randf_range(-0.5, 0.5) * slack.z - centre.z)
		return _grounded_pose(surface * turned, anchor)
	return Transform3D(Basis.IDENTITY, Vector3.INF)


## Leave floor items against a wall or beside furniture instead of in the open.
func _leaning_pose(index: int, bounds: AABB, anchor: Vector3) -> Variant:
	var room: PoiRoom = inside.rooms[index]
	var geometry := Furniture.room_geometry(room)
	var sockets: Array[Transform3D] = []
	var openings: Array[float] = []
	for door in geometry.doorways:
		sockets.append(door.pose)
		openings.append(door.opening.x)
	var sides := _open_sides(room, geometry)
	if sides.is_empty(): return null
	for attempt in FLOOR_ATTEMPTS:
		var side: Dictionary = sides[rng.randi_range(0, sides.size() - 1)]
		var facing := Basis(Vector3.UP, rng.randf_range(-0.4, 0.4) + rng.randi_range(0, 3) * PI / 2.0)
		var box := Transform3D(facing, Vector3.ZERO) * AABB(bounds.position - anchor, bounds.size)
		var normal: Vector3 = side.normal
		var reach := box.size[normal.abs().max_axis_index()] * 0.5 + rng.randf_range(LEAN_GAP.x, LEAN_GAP.y)
		var local: Vector3 = side.from.lerp(side.to, rng.randf()) + normal * reach
		local -= box.get_center().slide(Vector3.UP)
		if not _clear_of_doors(local, sockets, openings): continue
		var surface := room.global_transform * Transform3D(facing, local)
		var support := _support_height(surface.origin)
		if not is_finite(support): continue
		surface.origin.y = support
		var pose := _grounded_pose(surface, anchor)
		if _clear(pose, bounds) and can_approach(surface.origin, 0.75): return pose
	return null


## Room-local edges along the inner wall faces and around standing furniture.
func _open_sides(room: PoiRoom, geometry: Furniture.RoomGeometry) -> Array[Dictionary]:
	var sides: Array[Dictionary] = []
	var half := room.footprint * 0.5
	for wall in geometry.walls:
		if wall.position.y > geometry.floor_y + 0.1 or wall.end.y < 1.0: continue
		for axis in [Vector3.AXIS_X, Vector3.AXIS_Z]:
			var tangent := Vector3.AXIS_Z if axis == Vector3.AXIS_X else Vector3.AXIS_X
			if wall.size[axis] >= wall.size[tangent]: continue
			var normal := Vector3.ZERO
			normal[axis] = -signf(wall.get_center()[axis])
			_add_side(sides, wall, axis, tangent, normal)
	for layer in [^"Furnishings"]:
		for child: Node3D in room.get_node(layer).get_children():
			var data := Furniture.data_for(child)
			if data == null or not Furniture.requires_floor(data) or child.is_queued_for_deletion(): continue
			var box := child.transform * data.bounds
			for normal: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
				var axis := normal.abs().max_axis_index()
				var edge := box.get_support(normal)[axis] * signf(normal[axis])
				if edge > (half.x if axis == Vector3.AXIS_X else half.y) - 0.5: continue
				_add_side(sides, box, axis, Vector3.AXIS_Z if axis == Vector3.AXIS_X else Vector3.AXIS_X, normal)
	return sides


static func _add_side(sides: Array[Dictionary], box: AABB, axis: int, tangent: int, normal: Vector3) -> void:
	var from := Vector3.ZERO
	from[axis] = box.end[axis] if normal[axis] > 0.0 else box.position[axis]
	var to := from
	from[tangent] = box.position[tangent]
	to[tangent] = box.end[tangent]
	sides.append({"from": from, "to": to, "normal": normal})


func floor_pose(index: int, bounds: AABB, anchor: Vector3, hide_away: bool) -> Variant:
	var room: PoiRoom = inside.rooms[index]
	var points := _floor_points(index, room, hide_away)
	for local in points:
		var surface := room.to_global(local)
		var support := _support_height(surface)
		if not is_finite(support): continue
		surface.y = support
		var pose := _grounded_pose(Transform3D(Basis.IDENTITY, surface), anchor)
		if _clear(pose, bounds) and can_approach(surface, 0.55):
			return pose
	return null


## Every clear spot in a room, in no order, whether or not a path leads there.
func floor_poses(index: int, bounds: AABB) -> Array[Transform3D]:
	var room: PoiRoom = inside.rooms[index]
	var poses: Array[Transform3D] = []
	for local in _floor_points(index, room, false):
		var surface := room.to_global(local)
		var support := _support_height(surface)
		if not is_finite(support): continue
		surface.y = support
		var pose := _grounded_pose(Transform3D(Basis.IDENTITY, surface), Vector3.ZERO)
		if _clear(pose, bounds): poses.append(pose)
	return poses


func reserve(pose: Transform3D, bounds: AABB) -> void:
	occupied.append(pose * bounds)


func can_approach(point: Vector3, lateral: float) -> bool:
	var nearest := NavigationServer3D.map_get_closest_point(map, point)
	if absf(nearest.y - point.y) > 0.65 or (nearest - point).slide(Vector3.UP).length() > lateral: return false
	var path := NavigationServer3D.map_get_path(map, start, nearest, true)
	# A path to a closed-off pocket stops at the gap, so it must end on the point itself.
	return not path.is_empty() and path[-1].distance_to(nearest) <= 0.1


func _floor_points(index: int, room: PoiRoom, hide_away: bool) -> Array[Vector3]:
	const SPACING := 0.65
	var half := ((room.footprint * 0.5 - Vector2.ONE * 0.65) / SPACING).floor()
	var sockets: Array[Transform3D] = []
	var doors: Array[Transform3D] = []
	var openings: Array[float] = []
	for socket: PoiDoorSocket in room.get_node("DoorSockets").get_children():
		var pose := room.socket_transform(socket)
		sockets.append(pose)
		openings.append(socket.opening.x)
		if InteriorLayout.used(inside.layout, index, str(socket.socket_id)): doors.append(pose)
	var points: Array[Vector3] = []
	var scores: Dictionary[Vector3, float] = {}
	for x in range(-int(half.x), int(half.x) + 1):
		for z in range(-int(half.y), int(half.y) + 1):
			var point := Vector3(x * SPACING, 0.0, z * SPACING)
			if not _clear_of_doors(point, sockets, openings): continue
			points.append(point)
			var score := rng.randf()
			if hide_away:
				var nearest := INF
				for door in doors: nearest = minf(nearest, door.origin.distance_to(point))
				score += nearest + 0.25 * (absf(point.x) + absf(point.z))
			scores[point] = score
	points.sort_custom(func(a: Vector3, b: Vector3) -> bool: return scores[a] > scores[b])
	return points


func _clear_of_doors(point: Vector3, sockets: Array[Transform3D], openings: Array[float]) -> bool:
	for i in sockets.size():
		var local := sockets[i].affine_inverse() * point
		if absf(local.x) < openings[i] / 2.0 + 0.7 and local.z > -0.3 and local.z < 2.8: return false
	return true


func _support_height(point: Vector3, furniture: Node3D = null) -> float:
	var query := PhysicsRayQueryParameters3D.create(point + Vector3.UP * 0.04, point - Vector3.UP * 0.06, 1)
	var hit := space.intersect_ray(query)
	if hit.is_empty() or hit.normal.y <= 0.9 or (furniture != null and hit.collider != furniture): return INF
	return hit.position.y


func _clear(pose: Transform3D, bounds: AABB) -> bool:
	var box := BoxShape3D.new()
	box.size = bounds.size
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	query.collision_mask = 1
	query.transform = pose.translated_local(bounds.get_center())
	var area := pose * bounds
	for used in occupied:
		if area.grow(CONTACT_GAP).intersects(used): return false
	return space.intersect_shape(query, 1).is_empty()


func _grounded_pose(surface: Transform3D, anchor: Vector3) -> Transform3D:
	return surface.translated_local(Vector3.UP * CONTACT_GAP - anchor)
