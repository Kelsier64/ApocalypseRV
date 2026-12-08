extends RefCounted
## Initial poses against the baked interior. Track new occupancies before the
## physics server has synchronized actors added during the same build.

const Furniture := preload("res://world/poi_kit/poi_furniture_placement_rules.gd")
const CONTACT_GAP := 0.002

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


func item_pose(index: int, item: Item, furniture_allowed: bool) -> Variant:
	var room: PoiRoom = inside.rooms[index]
	var bounds := item.get_placement_bounds()
	# Keep the authored horizontal anchor and use collision for vertical contact.
	var anchor := item.get_floor_placement_origin()
	anchor.y = bounds.position.y
	if furniture_allowed:
		var slots := Furniture.loot_slots(room)
		while not slots.is_empty():
			var slot: Furniture.LootSlot = slots.pop_at(rng.randi_range(0, slots.size() - 1))
			var surface := room.global_transform * slot.pose
			var support := _support_height(surface.origin, slot.furniture)
			if not is_finite(support): continue
			surface.origin.y = support
			var pose := _grounded_pose(surface, anchor)
			var relative := surface.affine_inverse() * pose * bounds
			var envelope := AABB(Vector3(-slot.max_size.x / 2, 0, -slot.max_size.z / 2), slot.max_size)
			if not envelope.grow(0.001).encloses(relative): continue
			var data := Furniture.data_for(slot.furniture)
			var front := slot.furniture.global_basis * data.front
			var approach := surface.origin + front * (data.bounds.size.z / 2 + 0.55)
			approach.y = room.global_position.y
			if _clear(pose, bounds) and can_approach(approach, 0.55):
				return pose
	return floor_pose(index, bounds, anchor, false)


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


func reserve(pose: Transform3D, bounds: AABB) -> void:
	occupied.append(pose * bounds)


func can_approach(point: Vector3, lateral: float) -> bool:
	var nearest := NavigationServer3D.map_get_closest_point(map, point)
	if absf(nearest.y - point.y) > 0.65 or (nearest - point).slide(Vector3.UP).length() > lateral: return false
	var path := NavigationServer3D.map_get_path(map, start, nearest, true)
	return not path.is_empty() and path[-1].distance_to(nearest) <= 0.5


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
