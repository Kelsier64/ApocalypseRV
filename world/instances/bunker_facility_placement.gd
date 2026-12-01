extends RefCounted
## Place wall-mounted fixtures against the room shell before sockets are sealed.

const Rules := preload("res://world/poi_kit/poi_furniture_placement_rules.gd")
const FAN := preload("res://world/poi_kit/furniture/bunker/ventilation_fan.tscn")
const SPEAKER := preload("res://world/poi_kit/furniture/bunker/pa_speaker.tscn")
const TERMINAL := preload("res://world/poi_kit/furniture/bunker/terminal_screen.tscn")
const PIPE := preload("res://world/poi_kit/furniture/bunker/leaking_pipe.tscn")
const CONTACT := 0.02
const PENETRATION := 0.01
const FACING_TOLERANCE := 0.01


static func furnish(room: PoiRoom, bunker_seed: int, room_id: String) -> Array[BunkerFacilityProp]:
	var fixtures: Array[PackedScene] = []
	match room.room_id:
		&"entry": fixtures.assign([SPEAKER, TERMINAL])
		&"corridor_01", &"corridor_02": fixtures.assign([SPEAKER])
		&"passage_01", &"passage_02": fixtures.assign([FAN])
		&"small_01", &"medium_02": fixtures.assign([TERMINAL])
		&"small_02", &"small_03", &"large_02": fixtures.assign([PIPE])
		&"medium_01", &"hall_03": fixtures.assign([SPEAKER, FAN])
		&"large_01", &"hall_02": fixtures.assign([FAN, PIPE])
		&"hall_01": fixtures.assign([TERMINAL, SPEAKER])
	var placed: Array[BunkerFacilityProp] = []
	if fixtures.is_empty(): return placed
	var rng := RandomNumberGenerator.new()
	rng.seed = ("bunker-facility-v1:%d:%s" % [bunker_seed, room_id]).sha256_text().substr(0, 15).hex_to_int()
	var geometry := _geometry(room)
	var furnishings := room.get_node("Furnishings") as Node3D
	for scene in fixtures:
		var fixture := scene.instantiate() as Node3D
		var data := Rules.data_for(fixture)
		var height: float = fixture.get_meta(&"mount_height")
		var candidates := _wall_poses(geometry, data, height)
		while not candidates.is_empty():
			var pose: Transform3D = candidates.pop_at(rng.randi_range(0, candidates.size() - 1))
			if not Rules.placement_issues(data, pose, geometry, CONTACT, PENETRATION, FACING_TOLERANCE).is_empty():
				continue
			# The pipe needs a clear drop path and floor for its puddle and clamp.
			if fixture is BunkerFacilityProp and fixture.kind == BunkerFacilityProp.Kind.PIPE:
				var path := pose * AABB(Vector3(-0.24, -height + 0.02, 0.0), Vector3(0.48, height, 0.47))
				if geometry.obstacles.any(func(box: AABB) -> bool: return path.intersects(box)):
					continue
				geometry.obstacles.append(path)
			fixture.transform = furnishings.transform.affine_inverse() * pose
			fixture.set_meta(&"room_floor_offset", -height)
			furnishings.add_child(fixture)
			if scene == TERMINAL and room.get_meta(&"bunker_dark", false):
				var display := fixture.get_node("Display") as MeshInstance3D
				var material := display.get_active_material(0).duplicate() as StandardMaterial3D
				material.emission_enabled = false
				display.material_override = material
			geometry.obstacles.append(pose * data.bounds)
			geometry.obstacles.append_array(Rules.reserved_clearance(data, pose))
			if fixture is BunkerFacilityProp: placed.append(fixture)
			break
		if fixture.get_parent() == null: fixture.free()
	return placed


static func _geometry(room: PoiRoom) -> Rules.RoomGeometry:
	var geometry := Rules.RoomGeometry.new()
	geometry.footprint = room.footprint
	geometry.ceiling_y = room.clear_height
	for socket: PoiDoorSocket in room.get_node("DoorSockets").get_children():
		geometry.doorways.append(Rules.Doorway.new(str(socket.socket_id), room.socket_transform(socket), socket.opening))
	var exit := room.get_node_or_null("Walkway/Exit") as Marker3D
	if exit != null:
		var pose := room.global_transform.affine_inverse() * exit.global_transform
		pose.origin += pose.basis.z * 0.05
		geometry.doorways.append(Rules.Doorway.new("exit", pose, exit.get_meta("opening", Vector2(2.35, 2.8))))
	var room_space := room.global_transform.affine_inverse()
	for shape: CollisionShape3D in room.get_node("Collision").find_children("*", "CollisionShape3D", true, false):
		if shape.disabled or not shape.shape is BoxShape3D: continue
		var size: Vector3 = shape.shape.size
		var bounds := (room_space * shape.global_transform) * AABB(-size * 0.5, size)
		geometry.walls.append(bounds)
		geometry.obstacles.append(bounds)
	for mesh: MeshInstance3D in room.get_node("Visuals").get_children().filter(func(node: Node) -> bool: return node is MeshInstance3D):
		if mesh.mesh != null:
			geometry.obstacles.append((room_space * mesh.global_transform) * mesh.get_aabb())
	for layer in [&"Furnishings", &"Visuals"]:
		for child: Node3D in room.get_node(NodePath(layer)).get_children():
			var placement := Rules.data_for(child)
			if placement == null: continue
			var pose := room_space * child.global_transform
			geometry.obstacles.append(pose * placement.bounds)
			geometry.obstacles.append_array(Rules.reserved_clearance(placement, pose))
	return geometry


static func _wall_poses(room: Rules.RoomGeometry, data: PoiFurniturePlacement, height: float) -> Array[Transform3D]:
	var poses: Array[Transform3D] = []
	var half := room.footprint * 0.5
	for wall in room.walls:
		if wall.position.y > height or wall.end.y < height + data.bounds.end.y: continue
		for axis in [Vector3.AXIS_X, Vector3.AXIS_Z]:
			var tangent := Vector3.AXIS_Z if axis == Vector3.AXIS_X else Vector3.AXIS_X
			if wall.size[axis] >= minf(wall.size.y, wall.size[tangent]): continue
			var boundary := half.x if axis == Vector3.AXIS_X else half.y
			for side in [-1, 1]:
				var outside: float = wall.position[axis] if side < 0 else wall.end[axis]
				if not is_equal_approx(outside, side * boundary): continue
				var inward := Vector3.ZERO
				inward[axis] = -side
				var face: float = wall.end[axis] if side < 0 else wall.position[axis]
				var margin := data.bounds.size.x * 0.5 + 0.10
				var along := wall.position[tangent] + margin
				while along <= wall.end[tangent] - margin:
					var point := Vector3.UP * height
					point[axis] = face + inward[axis] * (-data.bounds.position.z)
					point[tangent] = along
					poses.append(Transform3D(Basis.looking_at(inward, Vector3.UP, true), point))
					along += 0.30
	return poses
