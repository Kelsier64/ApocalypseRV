extends RefCounted
class_name BunkerContent
## Initial content is rolled once using its own RNG, then only snapshots are restored.
const VERSION := 1
const CACHE: PackedScene = preload("res://world/instances/bunker_cache.tscn")
const JACKPOT := "res://world/loot_tables/bunker_jackpot.tres"
const SUPPLIES := [
	"res://world/loot_tables/bunker_shallow.tres",
	"res://world/loot_tables/bunker_mid.tres",
	"res://world/loot_tables/bunker_deep.tres",
]
const ENCOUNTER_CHANCE := 0.3
const ENCOUNTER_ROLL_SALT := 0x524f4c4c
const ENCOUNTER_ROOMS_PER_ROLL := 15
const ENCOUNTER_OPPORTUNITY_RANGE := Vector2i(1, 4)
const ENCOUNTER_ROOM_DISTANCE := 24.0
const ENCOUNTER_SPAWN_DISTANCE := 18.0
# Species weights apply after an encounter opportunity succeeds.
const ENEMY_TYPES := [
	{"scene": preload("res://enemies/raker.tscn"), "weight": 1},
]

static func populate(inside: Node3D) -> Dictionary:
	var loot := RandomNumberGenerator.new()
	loot.seed = int(inside.layout.seed) ^ 0x4c4f4f54
	var positions := RandomNumberGenerator.new()
	positions.seed = int(inside.layout.seed) ^ 0x4b554e4b
	var scope: String = inside.instance_id if not inside.instance_id.is_empty() else "seed:%d" % inside.layout.seed
	var prefix := "bunker:%s:" % scope
	var distances := InteriorLayout.distances(inside.layout)
	var eligible := eligible_rooms(inside.layout)
	eligible.sort_custom(func(a: int, b: int) -> bool:
		if is_equal_approx(distances[a], distances[b]): return a < b
		return distances[a] > distances[b])
	var reserved: Array[Vector3] = []
	var result := _place_jackpot(inside, prefix, eligible, loot, positions, reserved)
	_populate_enemies(inside, prefix, eligible, distances, reserved)
	if not eligible.is_empty():
		var bands: Array[Array] = [[], [], []]
		var max_distance := distances[eligible[0]]
		for index in eligible:
			var band := mini(floori(3.0 * distances[index] / max_distance), SUPPLIES.size() - 1)
			bands[band].append(index)
		for band in bands.size():
			_populate_supplies(inside, prefix + "band:%d:" % band, bands[band], band, loot, positions, reserved)
	return result

static func _place_jackpot(inside: Node3D, prefix: String, eligible: Array[int], loot: RandomNumberGenerator, positions: RandomNumberGenerator, reserved: Array[Vector3]) -> Dictionary:
	var jackpot := load(JACKPOT) as LootTable
	var cargo := jackpot.roll(loot).instantiate() as Item
	var bounds := cargo.get_placement_bounds()
	for index in eligible:
		var location := _position(inside, index, positions, reserved, bounds)
		if location.is_empty(): continue
		var identity := prefix + "cargo"
		_place_item(inside, cargo, identity, location.point)
		if cargo is OilBarrel:
			var fuel: Vector2 = cargo.scrap_yields[ItemNames.UNREFINED_FUEL]
			cargo.scrap_yields[ItemNames.UNREFINED_FUEL] = Vector2.ONE * fuel.y
		elif cargo.scene_file_path == "res://props/engine_upgraded.tscn":
			cargo.condition = 70.0
		cargo.set_meta("bunker_actor_id", identity)
		return {"version": VERSION, "cargo_id": identity, "cargo_room": inside.layout.rooms[index].id}
	cargo.free()
	return {"version": VERSION, "cargo_id": "", "cargo_room": ""}

static func eligible_rooms(layout: Dictionary) -> Array[int]:
	var eligible: Array[int] = []
	for i in range(1, layout.rooms.size()):
		var definition := InteriorLayout.definition(layout, i)
		var size: Vector3 = definition.describe().bounds.size
		if definition.role == &"ordinary" and size.x >= 5.0 and size.z >= 5.0:
			eligible.append(i)
	return eligible

static func _populate_supplies(inside: Node3D, prefix: String, rooms: Array, band: int, loot: RandomNumberGenerator, positions: RandomNumberGenerator, reserved: Array[Vector3]) -> void:
	var order := _shuffled(rooms, positions)
	var loose_rooms := clampi(ceili(rooms.size() / 5.0), 1, 4)
	var caches_left := clampi(ceili(rooms.size() / 12.0), 1, 2)
	var table := load(SUPPLIES[band]) as LootTable
	for index: int in order:
		var identity: String = prefix + inside.layout.rooms[index].id
		if caches_left > 0:
			var cache := CACHE.instantiate() as BunkerCache
			var pose: Variant = _cache_pose(inside, index, cache, positions, reserved)
			if pose != null:
				cache.cache_id = identity + ":cache"
				cache.transform = inside.navigation.global_transform.affine_inverse() * pose
				inside.navigation.add_child(cache)
				for slot in band + 1:
					cache.stock(table.roll(loot, ScavengeLoot.BULKY_SALVAGE), cache.cache_id + ":item:%d" % slot)
				inside.caches.append(cache)
				caches_left -= 1
			else:
				cache.free()
		if loose_rooms > 0:
			var placed := false
			for slot in band + 1:
				var location := _position(inside, index, positions, reserved)
				if location.is_empty(): break
				var scene := table.roll(loot)
				var supply_id := identity + ":supply:%d" % slot
				if scene.resource_path in ScavengeLoot.BULKY_SALVAGE:
					reserved.pop_back()
					if not place_bulky_supply(inside, scene, supply_id, index, positions, reserved): continue
				else:
					place_supply(inside, scene, supply_id, location.point)
				placed = true
			if placed: loose_rooms -= 1
		if caches_left == 0 and loose_rooms == 0: break

static func _cache_pose(inside: Node3D, index: int, cache: BunkerCache, rng: RandomNumberGenerator, reserved: Array[Vector3]) -> Variant:
	var room: PoiRoom = inside.rooms[index]
	var data := PoiFurniturePlacementRules.data_for(cache)
	var clearances: Array[AABB] = []
	var furnishings := room.get_node("Furnishings") as Node3D
	for model: Node3D in furnishings.get_children():
		var pose := furnishings.transform * model.transform
		var placement := PoiFurniturePlacementRules.data_for(model)
		if placement != null:
			clearances.append_array(PoiFurniturePlacementRules.reserved_clearance(placement, pose))
		if model is BunkerFacilityProp and model.kind == BunkerFacilityProp.Kind.PIPE:
			clearances.append(model.drop_clearance(pose))
	var half := room.footprint * 0.5
	var room_space := room.global_transform.affine_inverse()
	var candidates: Array[Transform3D] = []
	for node: CollisionShape3D in room.get_node("Collision").find_children("*", "CollisionShape3D", true, false):
		if node.disabled or not node.shape is BoxShape3D: continue
		var size: Vector3 = node.shape.size
		var wall := (room_space * node.global_transform) * AABB(-size * 0.5, size)
		if wall.position.y > 0.01 or wall.end.y < data.bounds.end.y: continue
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
				var along: float = wall.position[tangent] - data.bounds.position.x
				while along <= wall.end[tangent] - data.bounds.end.x:
					var point := Vector3.ZERO
					point[axis] = face + inward[axis] * (-data.bounds.position.z + 0.005)
					point[tangent] = along
					if _clear_of_doors(room, point):
						candidates.append(Transform3D(Basis.looking_at(inward, Vector3.UP, true), point))
					along += data.bounds.size.x * 0.5

	var box := BoxShape3D.new()
	# Lift the probe bottom off the floor while measuring occupied space.
	box.size = data.bounds.size - Vector3.UP * 0.02
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	query.collision_mask = 1
	var world := inside.get_world_3d()
	while not candidates.is_empty():
		var local: Transform3D = candidates.pop_at(rng.randi_range(0, candidates.size() - 1))
		var occupied := local * data.bounds
		if clearances.any(func(clearance: AABB) -> bool: return clearance.intersects(occupied)): continue
		var pose := room.global_transform * local
		if reserved.any(func(other: Vector3) -> bool: return absf(other.y - pose.origin.y) < 2.5 and Vector2(other.x - pose.origin.x, other.z - pose.origin.z).length() < 2.1): continue
		var approach := pose * Vector3(0, 0, data.bounds.end.z + 0.55)
		var nearest := NavigationServer3D.map_get_closest_point(world.navigation_map, approach)
		if absf(nearest.y - approach.y) > 0.65 or Vector2(nearest.x - approach.x, nearest.z - approach.z).length() > 0.3: continue
		query.transform = pose * Transform3D(Basis.IDENTITY, data.bounds.get_center() + Vector3.UP * 0.01)
		if not world.direct_space_state.intersect_shape(query, 1).is_empty(): continue
		reserved.append(pose.origin)
		return pose
	return null

static func place_supply(inside: Node3D, scene: PackedScene, identity: String, floor_point: Vector3) -> void:
	_place_item(inside, scene.instantiate() as Item, identity, floor_point)

static func place_bulky_supply(inside: Node3D, scene: PackedScene, identity: String, room_index: int, positions: RandomNumberGenerator, reserved: Array[Vector3]) -> bool:
	var item := scene.instantiate() as Item
	var location := _position(inside, room_index, positions, reserved, item.get_placement_bounds())
	if location.is_empty():
		item.free()
		return false
	_place_item(inside, item, identity, location.point)
	return true

static func _place_item(inside: Node3D, item: Item, identity: String, floor_point: Vector3) -> void:
	item.freeze = true
	inside.entities.add_child(item)
	var state := item.capture_item_state()
	ItemState.set_identity(state, identity)
	item.restore_item_state(state)
	item.global_position = floor_point + Vector3.UP * 0.02 - item.global_basis * item.get_floor_placement_origin()

static func _shuffled(rooms: Array, rng: RandomNumberGenerator) -> Array:
	var order := rooms.duplicate()
	for i in range(order.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var swap: int = order[i]
		order[i] = order[j]
		order[j] = swap
	return order

static func _populate_enemies(inside: Node3D, prefix: String, eligible: Array[int], distances: Array[float], reserved: Array[Vector3]) -> void:
	var seed_value: int = inside.layout.seed
	var positions := RandomNumberGenerator.new()
	positions.seed = seed_value ^ 0x454e454d
	var rolls := RandomNumberGenerator.new()
	rolls.seed = seed_value ^ ENCOUNTER_ROLL_SALT
	var species := RandomNumberGenerator.new()
	species.seed = seed_value ^ 0x42415252
	# Entry and the nearest rooms are safe from initial enemy spawns.
	var rooms := _shuffled(eligible, positions).filter(func(index: int) -> bool: return distances[index] >= ENCOUNTER_ROOM_DISTANCE)
	var opportunities := clampi(inside.rooms.size() / ENCOUNTER_ROOMS_PER_ROLL, ENCOUNTER_OPPORTUNITY_RANGE.x, ENCOUNTER_OPPORTUNITY_RANGE.y)
	var encounters: Dictionary[int, PackedScene] = {}
	for slot in mini(opportunities, rooms.size()):
		if rolls.randf() >= ENCOUNTER_CHANCE: continue
		var scene := _choose_enemy_scene(positions)
		if species.randf() < BarrelManSettings.BUNKER_CHANCE: scene = load(RoadSpawns.BARREL_MAN_SCENE)
		if scene != null: encounters[slot] = scene

	var enemy_count := 0
	for slot: int in encounters:
		# Start at the opportunity's room, then cycle through the remaining rooms.
		for offset in rooms.size():
			var index: int = rooms[(slot + offset) % rooms.size()]
			var location := _position(inside, index, positions, reserved, AABB(), ENCOUNTER_SPAWN_DISTANCE)
			if location.is_empty(): continue
			var enemy := encounters[slot].instantiate() as Monster
			configure_monster(enemy)
			enemy.process_mode = Node.PROCESS_MODE_DISABLED
			enemy.position = location.point
			enemy.set_meta("bunker_actor_id", prefix + "enemy:%d" % enemy_count)
			inside.entities.add_child(enemy)
			enemy_count += 1
			break

static func _choose_enemy_scene(rng: RandomNumberGenerator) -> PackedScene:
	var total := 0
	for entry: Dictionary in ENEMY_TYPES: total += maxi(0, int(entry.weight))
	if total <= 0: return null
	var roll := rng.randi_range(1, total)
	for entry: Dictionary in ENEMY_TYPES:
		roll -= maxi(0, int(entry.weight))
		if roll <= 0: return entry.scene
	return null

static func configure_monster(enemy: Monster) -> void:
	if enemy is BarrelMan: return
	enemy.requires_sight = true
	enemy.detection_range = 10.0
	enemy.lose_interest_range = 16.0
	enemy.wander_min_distance = 2.0
	enemy.wander_max_distance = 4.0

static func _position(inside: Node3D, index: int, rng: RandomNumberGenerator, reserved: Array[Vector3], cargo_bounds := AABB(), min_spawn_distance := 0.0) -> Dictionary:
	var room: PoiRoom = inside.rooms[index]
	var points: Array[Vector3] = []
	var jackpot := cargo_bounds.has_volume()
	var spacing := 0.5 if jackpot else 1.5
	# Derive candidate locations from the actual footprint, including future sizes.
	var half := room.footprint * 0.5 - Vector2.ONE * 1.2
	if jackpot:
		# Align the fine grid to the room centre so narrow clear areas are sampled.
		half = (half / spacing).floor() * spacing
	var x := -half.x
	while x <= half.x:
		var z := -half.y
		while z <= half.y:
			var point := Vector3(x, 0.0, z)
			if (jackpot or point.length() >= 1.5) and _clear_of_doors(room, point): points.append(room.to_global(point))
			z += spacing
		x += spacing
	var shape := CapsuleShape3D.new()
	shape.radius = 0.85
	shape.height = 2.4
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.collision_mask = 1
	var center := Vector3.UP * 1.25
	if jackpot:
		var box := BoxShape3D.new()
		box.size = cargo_bounds.size
		query.shape = box
		center = cargo_bounds.get_center() + Vector3.UP * (0.02 - cargo_bounds.position.y)
	var map := inside.get_world_3d().navigation_map
	var space := inside.get_world_3d().direct_space_state
	var spawn_origin: Vector3 = inside.spawn_transform().origin if min_spawn_distance > 0.0 else Vector3.ZERO
	while not points.is_empty():
		var pick := rng.randi_range(0, points.size() - 1)
		var point := points[pick]
		points.remove_at(pick)
		if reserved.any(func(other: Vector3) -> bool: return absf(other.y - point.y) < 2.5 and Vector2(other.x - point.x, other.z - point.z).length() < 2.1): continue
		var nav_point := NavigationServer3D.map_get_closest_point(map, point)
		# Recast voxelization raises this project's flat-floor mesh by 0.5 m.
		# Check planar alignment separately so supplies stay on the real floor.
		var max_offset := 0.75 if jackpot else 0.3
		if absf(nav_point.y - point.y) > 0.65 or Vector2(nav_point.x - point.x, nav_point.z - point.z).length() > max_offset: continue
		query.transform = Transform3D(Basis.IDENTITY, point + center)
		if not space.intersect_shape(query, 1).is_empty(): continue
		if min_spawn_distance > 0.0 and point.distance_to(spawn_origin) < min_spawn_distance: continue
		reserved.append(point)
		return {"point": point}
	return {}

static func _clear_of_doors(room: PoiRoom, point: Vector3) -> bool:
	for socket: PoiDoorSocket in room.get_node("DoorSockets").get_children():
		var local := room.socket_transform(socket).affine_inverse() * point
		if absf(local.x) < socket.opening.x / 2.0 + 0.7 and local.z > -0.3 and local.z < 2.8: return false
	return true

static func reachable(inside: Node3D, check_cargo := true) -> bool:
	var map := inside.get_world_3d().navigation_map
	var start: Vector3 = inside.navigation_anchor(0)
	var targets: Array[Vector3] = []
	for cache in inside.caches: targets.append(cache.global_position)
	if check_cargo:
		for actor in inside.entities.get_children():
			if actor is Item and actor.persistent_id == inside.content.get("cargo_id", ""): targets.append(actor.global_position)
	for target in targets:
		var nearest := NavigationServer3D.map_get_closest_point(map, target)
		if nearest.distance_to(target) > 1.5: return false
		var path := NavigationServer3D.map_get_path(map, start, nearest, true)
		if path.size() < 2 or path[-1].distance_to(nearest) > 0.5: return false
	return true
