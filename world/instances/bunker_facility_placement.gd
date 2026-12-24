extends RefCounted
## Place wall-mounted fixtures and standby generators around the room furniture.

const Furniture := preload("res://world/instances/bunker_room_furniture.gd")
const Rules := preload("res://world/poi_kit/poi_furniture_placement_rules.gd")
const FAN := preload("res://world/poi_kit/furniture/bunker/ventilation_fan.tscn")
const SPEAKER := preload("res://world/poi_kit/furniture/bunker/pa_speaker.tscn")
const TERMINAL := preload("res://world/poi_kit/furniture/bunker/terminal_screen.tscn")
const PIPE := preload("res://world/poi_kit/furniture/bunker/leaking_pipe.tscn")
const GENERATOR := preload("res://world/poi_kit/furniture/bunker/standby_generator.tscn")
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
	var geometry := Rules.room_geometry(room)
	for scene in fixtures:
		var fixture := mount(room, geometry, scene, rng)
		if fixture == null: continue
		if scene == TERMINAL and room.get_meta(&"bunker_dark", false):
			var display := fixture.get_node("Display") as MeshInstance3D
			var material := display.get_active_material(0).duplicate() as StandardMaterial3D
			material.emission_enabled = false
			display.material_override = material
		if fixture is BunkerFacilityProp: placed.append(fixture)
	return placed


## Put one wall fixture on a free stretch of wall, or return null.
static func mount(room: PoiRoom, geometry: Rules.RoomGeometry, scene: PackedScene, rng: RandomNumberGenerator) -> Node3D:
	var furnishings := room.get_node("Furnishings") as Node3D
	var fixture := scene.instantiate() as Node3D
	var data := Rules.data_for(fixture)
	var height: float = fixture.get_meta(&"mount_height")
	var candidates := wall_poses(geometry, data, height)
	while not candidates.is_empty():
		var pose: Transform3D = candidates.pop_at(rng.randi_range(0, candidates.size() - 1))
		if not Rules.placement_issues(data, pose, geometry, CONTACT, PENETRATION, FACING_TOLERANCE).is_empty():
			continue
		# The pipe needs a clear drop path and floor for its puddle and clamp.
		if fixture is BunkerFacilityProp and fixture.kind == BunkerFacilityProp.Kind.PIPE:
			var path: AABB = fixture.drop_clearance(pose)
			if geometry.obstacles.any(func(box: AABB) -> bool: return path.intersects(box)):
				continue
			geometry.obstacles.append(path)
		fixture.transform = furnishings.transform.affine_inverse() * pose
		fixture.set_meta(&"room_floor_offset", -height)
		furnishings.add_child(fixture)
		geometry.obstacles.append(pose * data.bounds)
		geometry.obstacles.append_array(Rules.reserved_clearance(data, pose))
		return fixture
	fixture.free()
	return null


## Try the mechanical hall and workshop first. Both are optional in the layout.
## The entry remains available on unusually small top floors.
static func place_generator(rooms: Array[PoiRoom], bunker_seed: int, floor_index: int) -> BunkerGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = ("bunker-generator:%d:%d" % [bunker_seed, floor_index]).sha256_text().substr(0, 15).hex_to_int()
	var generator := GENERATOR.instantiate() as BunkerGenerator
	var data := Rules.data_for(generator)
	var candidates := rooms.duplicate()
	candidates.sort_custom(func(a: PoiRoom, b: PoiRoom) -> bool:
		var rank_a := _generator_priority(a)
		var rank_b := _generator_priority(b)
		return str(a.name) < str(b.name) if rank_a == rank_b else rank_a < rank_b)
	for room: PoiRoom in candidates:
		if _fit_generator(room, generator, data, rng): return generator
	# Every wall is taken: clear optional furniture out of the way in the best room.
	for room: PoiRoom in candidates:
		if Furniture.make_way(room, func() -> Array[AABB]:
			if not _fit_generator(room, generator, data, rng): return []
			var areas := Rules.reserved_clearance(data, generator.transform)
			areas.append(generator.transform * data.bounds)
			return areas):
			return generator
	generator.free()
	return null


static func _fit_generator(room: PoiRoom, generator: BunkerGenerator, data: PoiFurniturePlacement, rng: RandomNumberGenerator) -> bool:
	if room.room_id == &"stairs": return false
	var geometry := Rules.room_geometry(room)
	var furnishings := room.get_node("Furnishings") as Node3D
	for fixture in furnishings.get_children():
		if fixture is BunkerFacilityProp and fixture.kind == BunkerFacilityProp.Kind.PIPE:
			geometry.obstacles.append(fixture.drop_clearance(furnishings.transform * fixture.transform))
	var poses := wall_poses(geometry, data, geometry.floor_y)
	while not poses.is_empty():
		var wall: Transform3D = poses.pop_at(rng.randi_range(0, poses.size() - 1))
		for setback: float in [0.18, 0.45, 0.8, 0.08]:
			var pose := wall.translated_local(Vector3.BACK * setback)
			if not Rules.placement_issues(data, pose, geometry, CONTACT, PENETRATION, FACING_TOLERANCE).is_empty(): continue
			generator.transform = furnishings.transform.affine_inverse() * pose
			furnishings.add_child(generator)
			return true
	return false


static func _generator_priority(room: PoiRoom) -> int:
	match room.room_id:
		&"hall_02": return 0
		&"large_02": return 1
		&"entry": return 3
	return 2


static func wall_poses(room: Rules.RoomGeometry, data: PoiFurniturePlacement, height: float) -> Array[Transform3D]:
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
