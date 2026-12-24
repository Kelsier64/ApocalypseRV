extends RefCounted
class_name PoiFurniturePlacementRules
## Room-local geometry for both authored placements and unparented candidates.

const DOOR_DEPTH := 2.0


class Doorway:
	var id: String
	var pose: Transform3D
	var opening: Vector2

	func _init(door_id: String, threshold: Transform3D, size: Vector2) -> void:
		id = door_id
		pose = threshold
		opening = size

	## The threshold's +Z points into the room. Shrink all faces by the tolerance.
	func volume(tolerance: float) -> AABB:
		return AABB(Vector3(-opening.x / 2.0, 0, 0) + Vector3.ONE * tolerance,
			Vector3(opening.x, opening.y, DOOR_DEPTH) - Vector3.ONE * (2.0 * tolerance))


class RoomGeometry:
	var footprint: Vector2
	var floor_y := 0.0
	var ceiling_y: float
	var walls: Array[AABB] = []
	var obstacles: Array[AABB] = []
	var doorways: Array[Doorway] = []


class LootSlot:
	var furniture: Node3D
	var index: int
	var pose: Transform3D
	var max_size: Vector3


static func data_for(model: Node) -> PoiFurniturePlacement:
	return model.get_meta(&"placement", null) as PoiFurniturePlacement if model.has_meta(&"placement") else null


## Collect room-local geometry. Sockets already sealed with a wall are not doorways.
static func room_geometry(room: PoiRoom) -> RoomGeometry:
	var geometry := RoomGeometry.new()
	geometry.footprint = room.footprint
	geometry.ceiling_y = room.clear_height
	for socket: PoiDoorSocket in room.get_node("DoorSockets").get_children():
		if room.has_node("Collision/Sealed_" + str(socket.socket_id)): continue
		geometry.doorways.append(Doorway.new(str(socket.socket_id), room.socket_transform(socket), socket.opening))
	var exit := room.get_node_or_null("Walkway/Exit") as Marker3D
	if exit != null:
		var pose := _room_pose(room, exit)
		pose.origin += pose.basis.z * 0.05
		geometry.doorways.append(Doorway.new("exit", pose, exit.get_meta("opening", Vector2(2.35, 2.8))))
	for shape: CollisionShape3D in room.get_node("Collision").find_children("*", "CollisionShape3D", true, false):
		if shape.disabled or not shape.shape is BoxShape3D: continue
		var size: Vector3 = shape.shape.size
		var bounds := _room_pose(room, shape) * AABB(-size * 0.5, size)
		geometry.walls.append(bounds)
		geometry.obstacles.append(bounds)
	# Rooms that batch their shell into room-sized meshes list their fittings themselves.
	var batched := "fittings" in room
	if batched: geometry.obstacles.append_array(room.get("fittings"))
	for child in room.get_node("Visuals").get_children():
		if not batched and child is MeshInstance3D and child.mesh != null and not child.is_queued_for_deletion():
			var bounds: AABB = _room_pose(room, child) * child.get_aabb()
			# Floor markings and flat decals do not obstruct furniture or its approach.
			if bounds.end.y > geometry.floor_y + 0.02: geometry.obstacles.append(bounds)
	for layer in [^"Furnishings", ^"Visuals"]:
		for child: Node3D in room.get_node(layer).get_children():
			var placement := data_for(child)
			if placement == null: continue
			var pose := _room_pose(room, child)
			geometry.obstacles.append(pose * placement.bounds)
			geometry.obstacles.append_array(reserved_clearance(placement, pose))
	return geometry


static func _room_pose(room: PoiRoom, child: Node3D) -> Transform3D:
	# Compose authored transforms so the layout's position and rotation cannot
	# introduce microscopic intersections between the floor and furniture.
	var pose := child.transform
	var parent := child.get_parent_node_3d()
	while parent != room:
		pose = parent.transform * pose
		parent = parent.get_parent_node_3d()
	return pose


static func loot_slots(room: PoiRoom) -> Array[LootSlot]:
	var slots: Array[LootSlot] = []
	for layer_name in [^"Furnishings", ^"Visuals"]:
		var layer := room.get_node_or_null(layer_name) as Node3D
		if layer == null: continue
		for child in layer.get_children():
			var model := child as Node3D
			if model == null or model.is_queued_for_deletion() or not model.visible: continue
			var data := data_for(model)
			if data == null: continue
			var pose := layer.transform * model.transform
			for index in data.loot_slots.size():
				var envelope := data.loot_slots[index]
				var origin := envelope.get_center()
				origin.y = envelope.position.y
				var slot := LootSlot.new()
				slot.furniture = model
				slot.index = index
				slot.pose = pose * Transform3D(Basis.IDENTITY, origin)
				slot.max_size = envelope.size
				slots.append(slot)
	return slots


static func hangs_freely(data: PoiFurniturePlacement, model: Node, part: Node) -> bool:
	for path in data.hanging_parts:
		var hanging := model.get_node_or_null(path)
		if hanging != null and (hanging == part or hanging.is_ancestor_of(part)):
			return true
	return false


static func requires_floor(data: PoiFurniturePlacement) -> bool:
	return data.type == PoiFurniturePlacement.Type.FREE_STANDING or data.type == PoiFurniturePlacement.Type.AGAINST_WALL


static func requires_wall(data: PoiFurniturePlacement) -> bool:
	return data.type == PoiFurniturePlacement.Type.AGAINST_WALL or data.type == PoiFurniturePlacement.Type.WALL_MOUNTED


static func occupies_doorway(top: float, collides: bool, ankle_height: float) -> bool:
	return collides or top >= ankle_height


## Return actionable rule IDs. Obstacles exclude the candidate and include
## reserved volumes from already placed furniture if their clearance must be kept.
static func placement_issues(data: PoiFurniturePlacement, pose: Transform3D, room: RoomGeometry,
		contact: float, penetration: float, facing_tolerance: float) -> PackedStringArray:
	if data == null or not data.is_valid() or not pose.is_finite():
		return PackedStringArray(["placement-data"])
	if (not pose.basis.is_conformal() or not pose.basis.get_scale().is_equal_approx(Vector3.ONE)
			or not pose.basis.y.is_equal_approx(Vector3.UP) or pose.basis.determinant() < 0.0):
		return PackedStringArray(["placement-pose"])
	var issues := mount_issues(data, pose, room, contact, facing_tolerance)
	var bounds := pose * data.bounds
	var half := room.footprint / 2.0
	var inside := AABB(Vector3(-half.x, room.floor_y, -half.y),
		Vector3(room.footprint.x, room.ceiling_y - room.floor_y, room.footprint.y))
	if not inside.grow(contact).encloses(bounds):
		issues.append("footprint")
	for door in room.doorways:
		if (door.pose * door.volume(penetration)).intersects(bounds):
			issues.append("door")
			break
	if _intersects_any(bounds, room.obstacles, penetration):
		issues.append("overlap")
	for reservation in reserved_clearance(data, pose):
		if _intersects_any(reservation, room.obstacles):
			issues.append("clearance")
			break
	return issues


## Bounds in room coordinates so a generator can reserve the same space for
## subsequent candidates. Each neighbour contributes half the row spacing.
static func reserved_clearance(data: PoiFurniturePlacement, pose: Transform3D) -> Array[AABB]:
	var areas: Array[AABB] = []
	var box := data.bounds
	if data.front_clearance > 0.0:
		var front_z := box.end.z if data.front == Vector3.BACK else box.position.z - data.front_clearance
		areas.append(pose * AABB(Vector3(box.position.x, box.position.y, front_z),
			Vector3(box.size.x, box.size.y, data.front_clearance)))
	var spacing := data.row_spacing * 0.5
	if spacing > 0.0:
		var size := Vector3(spacing, box.size.y, box.size.z)
		areas.append(pose * AABB(box.position - Vector3(spacing, 0, 0), size))
		areas.append(pose * AABB(Vector3(box.end.x, box.position.y, box.position.z), size))
	return areas


static func mount_issues(data: PoiFurniturePlacement, pose: Transform3D, room: RoomGeometry,
		contact: float, facing_tolerance: float) -> PackedStringArray:
	var issues := PackedStringArray()
	var bounds := pose * data.bounds
	if requires_floor(data) and absf(bounds.position.y - room.floor_y) > contact:
		issues.append("floor-gap")
	if data.type == PoiFurniturePlacement.Type.CEILING_HUNG and absf(bounds.end.y - room.ceiling_y) > contact:
		issues.append("ceiling-gap")
	if requires_wall(data):
		var wall := nearest_wall(bounds, room, contact)
		if absf(wall.gap) > contact: issues.append("wall-gap")
		if wall.inward != Vector3.ZERO and (pose.basis * data.front).angle_to(wall.inward) > facing_tolerance:
			issues.append("wall-facing")
	return issues


static func nearest_wall(bounds: AABB, room: RoomGeometry, contact: float) -> Dictionary:
	var gap := INF
	var inward := Vector3.ZERO
	for wall in room.walls:
		for axis in [Vector3.AXIS_X, Vector3.AXIS_Z]:
			var tangent := Vector3.AXIS_Z if axis == Vector3.AXIS_X else Vector3.AXIS_X
			if wall.size[axis] >= minf(wall.size.y, wall.size[tangent]): continue
			var boundary := room.footprint.x / 2.0 if axis == Vector3.AXIS_X else room.footprint.y / 2.0
			for side in [-1, 1]:
				var edge: float = wall.position[axis] if side < 0 else wall.end[axis]
				if absf(edge - side * boundary) > contact: continue
				if bounds.end.y <= wall.position.y or bounds.position.y >= wall.end.y: continue
				if bounds.end[tangent] <= wall.position[tangent] or bounds.position[tangent] >= wall.end[tangent]: continue
				var separation: float = bounds.position[axis] - wall.end[axis] if side < 0 else wall.position[axis] - bounds.end[axis]
				if absf(separation) >= absf(gap): continue
				gap = separation
				inward = Vector3.ZERO
				inward[axis] = -side
	return {"gap": gap, "inward": inward}


static func _intersects_any(box: AABB, others: Array[AABB], tolerance := 0.0) -> bool:
	for other in others:
		var overlap := box.intersection(other).size
		if minf(overlap.x, minf(overlap.y, overlap.z)) > tolerance:
			return true
	return false
