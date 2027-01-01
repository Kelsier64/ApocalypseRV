extends SceneTree
## Run after the project import:
## godot --headless --path . --script res://scripts/agent/audit_bunker_models.gd
## Findings and audit errors exit 1.

const ROOM_DIR := "res://world/poi_kit/rooms/bunker/v2"
const FURNITURE_DIR := "res://world/poi_kit/furniture/bunker"
const Rules := preload("res://world/poi_kit/poi_furniture_placement_rules.gd")
const Furniture := preload("res://world/instances/bunker_room_furniture.gd")
const Stairs := preload("res://world/instances/bunker_stair_variation.gd")
const StairFixture := preload("res://tests/support/bunker_stair_fixture.gd")
const SEEDS := [1, 42, 44]
const STAIR_SEEDS := 12
const STATION := "station"
const ANKLE_HEIGHT := 0.10
const CONTACT := 0.025
const MIN_SUPPORT_WIDTH := 0.025
const ITEM_SUPPORT_FRACTION := 0.10
const PENETRATION := 0.015
const FOOTPRINT_TOLERANCE := 0.02
const ORIGIN_TOLERANCE := 0.05
const COLLISION_TOLERANCE := 0.10
const FACING_TOLERANCE := deg_to_rad(15.0)
const RAY_GRID := 7


class Piece:
	var node: Node3D
	var shape: Shape3D
	var pose: Transform3D
	var bounds: AABB
	var samples: PackedVector3Array
	var support_width: float
	var thin := false
	var grounded := false
	var hangs_freely := false
	var placement_bounds := AABB()


var _world := World3D.new()
var _target: RID
var _visual: RID
var _sphere := SphereShape3D.new()
var _query := PhysicsShapeQueryParameters3D.new()
var _ray := PhysicsRayQueryParameters3D.new()
var _mesh_cache: Dictionary = {}
var _findings: Dictionary = {}
var _checked_models: Dictionary = {}
var _unclassified: Dictionary = {}
var _scope := ""
var _location := ""
var _audit_errors := 0
var _rooms_checked := 0
var _crates_checked := 0
var _loose_checked := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_target = _body(1)
	_visual = _body(2)
	_sphere.radius = CONTACT
	_query.collision_mask = 1
	_ray.hit_back_faces = true
	_check_geometry_queries()
	_check_placement_rules()

	var room_paths := _room_paths(ROOM_DIR)
	for path in room_paths:
		var scene := load(path) as PackedScene
		var room := scene.instantiate() as PoiRoom if scene != null else null
		if room == null:
			_error("Cannot instantiate room " + path)
			continue
		root.add_child(room)
		_audit_room(room, "authored")
		var procedural := Furniture.ROOMS.has(room.room_id)
		room.free()
		if procedural: _audit_furniture_seeds(scene)
	if _rooms_checked == 0:
		_error("No authored rooms found")

	_location = "furniture catalog"
	for path in _room_paths(FURNITURE_DIR):
		var model := (load(path) as PackedScene).instantiate() as Node3D
		root.add_child(model)
		_audit_model(model, model)
		model.free()

	for layout in StairFixture.LAYOUTS: await _audit_stairs(layout)
	for seed in SEEDS:
		await _build(seed, &"bunker", "seed %d" % seed)
	# The column hall's doors are portal markers rather than traversal sockets.
	# Build the production room so the audit reads the actual thresholds.
	await _build(SEEDS[0], &"bunker_dark_column_hall", "column hall")
	# The relay stations' ground floor stands on the same furniture rules, in two room sizes.
	for seed in SEEDS:
		for area: float in [1000.0, 2600.0]: await _build(seed, &"megashelter", STATION + " seed %d, %d m2" % [seed, area], area)

	var keys := _findings.keys()
	keys.sort()
	var counts: Dictionary = {}
	for key: String in keys:
		var check := key.get_slice(" | ", 0)
		counts[check] = int(counts.get(check, 0)) + 1
		print("FINDING ", key, " [", ", ".join(_findings[key]), "]")
	var assets := _unclassified.keys()
	assets.sort()
	for asset in assets:
		print("UNCLASSIFIED placement | ", asset)
	var single_model := 0
	var crates := 0
	for check in counts:
		if check in ["origin", "collision", "visual", "scale", "placement-data"]:
			single_model += counts[check]
		elif check.begins_with("crate-"):
			crates += counts[check]
	print("BUNKER AUDIT rooms=%d models=%d crates=%d loose_items=%d findings=%d errors=%d %s" % [
		_rooms_checked, _checked_models.size(), _crates_checked, _loose_checked, keys.size(),
		_audit_errors, JSON.stringify(counts, "", true)])
	print("BUNKER AUDIT single_model=%d room=%d crate=%d unclassified=%d" %
		[single_model, keys.size() - single_model - crates, crates, assets.size()])
	PhysicsServer3D.free_rid(_visual)
	PhysicsServer3D.free_rid(_target)
	var failed := _audit_errors > 0 or not keys.is_empty() or not assets.is_empty()
	if not failed:
		print("PASS: Bunker room scenes and fixed-seed generation")
	quit(1 if failed else 0)


func _room_paths(directory: String) -> PackedStringArray:
	var paths := PackedStringArray()
	for file in DirAccess.get_files_at(directory):
		if file.get_extension() == "tscn": paths.append(directory.path_join(file))
	for subdir in DirAccess.get_directories_at(directory):
		paths.append_array(_room_paths(directory.path_join(subdir)))
	return paths


func _audit_furniture_seeds(scene: PackedScene) -> void:
	var draws: Array = []
	for seed in SEEDS + [SEEDS[0]]:
		var room := scene.instantiate() as PoiRoom
		root.add_child(room)
		Furniture.furnish(room, seed, "r001")
		var layout: Array = []
		for piece: StaticBody3D in room.get_node("Furnishings").get_children():
			layout.append([piece.scene_file_path, piece.transform])
		draws.append(layout)
		var required := 0
		var plan: Dictionary = Furniture.ROOMS[room.room_id]
		for row: Array in plan.rows: required += row.size()
		if plan.has("islands"): required += plan.island_count.x
		if layout.size() < required:
			_error("%s seed %d omitted furniture" % [room.room_id, seed])
		if draws.size() <= SEEDS.size(): _audit_room(room, "furniture seed %d" % seed)
		room.free()
	if draws[0] != draws[-1] or draws.slice(1, -1).all(func(draw: Array) -> bool: return draw == draws[0]):
		_error("%s did not produce repeatable seed-dependent furniture" % scene.resource_path)


## Build one stair layout for a run of seeds, then the first again.
func _audit_stairs(layout: String) -> void:
	var seeds: Array[int] = []
	var kinds := {}
	for seed in range(1, STAIR_SEEDS + 1):
		kinds[Stairs.under(seed, str(StairFixture.saved(seed, layout).layout.rooms[1].id))] = true
		seeds.append(seed)
	if kinds.size() != Stairs.Under.size(): _error("%s seeds miss a kind of space below the stairs" % layout)
	var looks: Array[String] = []
	for seed in seeds + [seeds[0]]:
		var label := "%s seed %d" % [layout, seed]
		var viewport := SubViewport.new()
		viewport.own_world_3d = true
		root.add_child(viewport)
		var bunker := PoiInterior.new()
		viewport.add_child(bunker)
		if not await bunker.build(seed, StairFixture.saved(seed, layout)):
			_error("PoiInterior.build failed for " + label)
			viewport.free()
			continue
		var room := bunker.rooms[1]
		looks.append(_stair_look(room))
		if looks.size() <= seeds.size():
			_audit_room(room, label)
			_audit_flights(bunker, room, label)
		viewport.free()
	if looks.size() <= seeds.size(): return
	if looks[0] != looks[-1]: _error(layout + " changes between visits with the same seed")
	for i in seeds.size():
		if looks.find(looks[i]) != i: _error("%s looks the same for two seeds" % layout)


func _stair_look(room: PoiRoom) -> String:
	var parts: Array = []
	for node: Node3D in room.get_node("Furnishings").get_children() + room.get_node("Visuals").get_children():
		parts.append([node.name, node.transform, (node as MeshInstance3D).mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] if node is MeshInstance3D else null])
	return var_to_str(parts).sha256_text()


## Both ways between the doors, staying on the flights of a lit room.
func _audit_flights(bunker: PoiInterior, room: PoiRoom, label: String) -> void:
	var map := bunker.navigation.get_navigation_map()
	var mesh := bunker.navigation.navigation_mesh
	var ends: Array[Vector3] = []
	for id: StringName in [&"lower", &"upper"]:
		ends.append(room.global_transform * room.socket_transform(room.get_socket(id)) * Vector3(0, 0, Rules.DOOR_DEPTH * 0.5))
	for way: Array in [[ends[0], ends[1]], [ends[1], ends[0]]]:
		var path := NavigationServer3D.map_get_path(map, way[0], way[1], true)
		if path.is_empty() or (path[0] - way[0]).slide(Vector3.UP).length() > mesh.agent_radius or (path[-1] - way[1]).slide(Vector3.UP).length() > mesh.agent_radius:
			_error("%s cannot be walked from door to door: %s" % [label, path])
			continue
		for i in range(1, path.size()):
			var step := path[i] - path[i - 1]
			if absf(step.y) > mesh.agent_height * 0.5 and rad_to_deg(atan2(absf(step.y), Vector2(step.x, step.z).length())) > mesh.agent_max_slope + 5.0:
				_error(label + " has a route that skips its flights")
	# A faulty tube blacks out for a moment. The others stay on.
	if room.find_children("*", "Light3D", true, false).any(func(light: Light3D) -> bool: return not light.visible and not light.has_meta(&"bunker_fault")):
		_error(label + " has an unlit lamp")


func _build(seed: int, profile: StringName, label: String, exterior_area := 1000.0) -> void:
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	root.add_child(viewport)
	var bunker := PoiInterior.new()
	bunker.profile_id = profile
	bunker.exterior_area = exterior_area
	viewport.add_child(bunker)
	if not await bunker.build(seed):
		_error("PoiInterior.build failed for %s (%s)" % [label, profile])
		viewport.free()
		return
	await process_frame # Finish removing sealed sockets' old visual frames.
	var items_by_room: Dictionary = {}
	for object in bunker.entities.get_children():
		if not object is Item: continue
		var room := _containing_room(bunker.rooms, object.global_position)
		if room == null:
			_scope = str(profile)
			_location = label
			_add("outside-room", object, object, "origin is outside every room: %s" % _name(object))
			continue
		if not items_by_room.has(room): items_by_room[room] = []
		items_by_room[room].append(object)

	var doors_by_room: Dictionary = {}
	for entrance: PoiEntrance in [bunker.exit_door] + bunker.link_doors.values():
		for trigger: CollisionShape3D in entrance.get_children():
			if not trigger.shape is BoxShape3D: continue
			var size: Vector3 = trigger.shape.size
			var threshold := trigger.global_transform * Transform3D(Basis.IDENTITY, Vector3(0, -size.y / 2, size.z / 2))
			var room := _containing_room(bunker.rooms, threshold.origin)
			if room == null:
				_error("Cannot locate %s in %s" % [entrance.name, label])
				continue
			if not doors_by_room.has(room): doors_by_room[room] = []
			doors_by_room[room].append(Rules.Doorway.new(str(entrance.name), room.global_transform.affine_inverse() * threshold, Vector2(size.x, size.y)))

	for index in bunker.rooms.size():
		var room := bunker.rooms[index]
		var doors: Array = doors_by_room.get(room, [])
		for socket: PoiDoorSocket in room.get_node("DoorSockets").get_children():
			if InteriorLayout.used(bunker.layout, index, str(socket.socket_id)):
				doors.append(Rules.Doorway.new(str(socket.socket_id), room.socket_transform(socket), socket.opening))
		_audit_room(room, "%s %s" % [label, room.name], items_by_room.get(room, []), doors)

	# Audit the production maintenance stairwell when this seed exposes its branch.
	var stairwell := profile == &"bunker" and bunker.link_doors.has(&"bunker_stairwell")
	viewport.free()
	if stairwell:
		var branch_seed := ("bunker-link:v1:%d:bunker_stairwell" % seed).sha256_text().substr(0, 15).hex_to_int()
		await _build(branch_seed, &"bunker_stairwell", "%s maintenance stairwell" % label)


func _containing_room(rooms: Array[PoiRoom], position: Vector3) -> PoiRoom:
	for room in rooms:
		var point := room.to_local(position)
		if room.occupancy().grow(FOOTPRINT_TOLERANCE).has_point(point): return room
	return null


func _audit_room(room: PoiRoom, location: String, objects: Array = [], open_doors: Variant = null) -> void:
	_rooms_checked += 1
	_scope = room.scene_file_path.get_file().get_basename()
	_location = location
	var room_space := room.global_transform.affine_inverse()
	var collision := room.get_node("Collision")
	var furnishings := room.get_node("Furnishings")
	var shell := room.get_node("Visuals")
	var room_meshes := _meshes(room, room_space)
	var wall_shapes := _shapes(collision, room_space)
	var geometry := Rules.RoomGeometry.new()
	geometry.footprint = room.footprint
	geometry.ceiling_y = room.clear_height
	var doors: Array = open_doors if open_doors != null else []
	if open_doors == null:
		for socket: PoiDoorSocket in room.get_node("DoorSockets").get_children():
			doors.append(Rules.Doorway.new(str(socket.socket_id), room.socket_transform(socket), socket.opening))
	geometry.doorways.assign(doors)
	for wall in wall_shapes:
		if wall.shape is BoxShape3D: geometry.walls.append(wall.bounds)
	var furniture := {}
	var placed := {}
	var models: Array[Node] = furnishings.get_children()
	for child in shell.get_children():
		if not child.scene_file_path.is_empty(): models.append(child)
	for candidate in models + objects:
		var model := candidate as Node3D
		if model == null or model is Light3D: continue
		var meshes := _meshes(model, room_space)
		var shapes := _shapes(model, room_space)
		if model in objects: room_meshes.append_array(meshes)
		furniture[model] = shapes
		_audit_model(model, room)
		if model is BunkerCache:
			_crates_checked += 1
		elif model is Item:
			_loose_checked += 1
			# The smaller assembly can use proportionally smaller supports.
			var item_size := _bounds(meshes).size
			var support_width := minf(MIN_SUPPORT_WIDTH, item_size[item_size.max_axis_index()] * ITEM_SUPPORT_FRACTION)
			for part in meshes:
				part.thin = part.support_width < support_width
		var placement := Rules.data_for(model)
		if placement != null:
			placed[model] = room_space * model.global_transform
		elif model.get_parent() == furnishings:
			var asset := model.scene_file_path.get_file().get_basename()
			_unclassified[asset if not asset.is_empty() else _name(model)] = true

	for model: Node3D in placed:
		geometry.obstacles.clear()
		for wall in wall_shapes:
			geometry.obstacles.append(wall.bounds.grow(-PENETRATION))
		for other: Node3D in placed:
			if other == model: continue
			var occupied: AABB = placed[other] * Rules.data_for(other).bounds
			geometry.obstacles.append(occupied.grow(-PENETRATION))
		for issue in Rules.placement_issues(Rules.data_for(model), placed[model], geometry, CONTACT, PENETRATION, FACING_TOLERANCE):
			_add(issue, model, room, "declared placement violates " + issue)

	var half := room.footprint * 0.5
	for part in room_meshes:
		var box := part.bounds
		var model: Node = part.node
		while model != null and model != room:
			var placement := Rules.data_for(model)
			if placement != null:
				part.placement_bounds = room_space * model.global_transform * placement.bounds
				part.hangs_freely = Rules.hangs_freely(placement, model, part.node)
				break
			model = model.get_parent()
		var excess := maxf(maxf(-half.x - box.position.x, box.end.x - half.x),
			maxf(-half.y - box.position.z, box.end.z - half.y))
		if excess > FOOTPRINT_TOLERANCE:
			_add("footprint", part.node, room, "extends %.3f m beyond footprint" % excess)
		# Anchor base-level shell meshes against real foundation collision. Procedural
		# rooms batch structural meshes, so collision node names need not match.
		if model == room and (shell.is_ancestor_of(part.node) or collision.is_ancestor_of(part.node)):
			if box.position.y <= CONTACT and box.end.y >= -CONTACT:
				for foundation in wall_shapes:
					if foundation.bounds.position.y > CONTACT or foundation.bounds.end.y < -CONTACT: continue
					if _touches(part, foundation):
						part.grounded = true
						break
		elif model != null and model != room and not part.hangs_freely:
			var placement := Rules.data_for(model)
			for support in wall_shapes:
				if _mount_surface(placement, support.bounds, geometry) and _touches(part, support):
					part.grounded = true
					break
		for surface in part.node.mesh.get_surface_count():
			if part.node.get_active_material(surface) == null:
				_add("material", part.node, room, "surface %d has no active material" % surface)

	_audit_support(room, room_meshes)
	_audit_overlaps(room, furniture, wall_shapes)
	# Stations hang ducts and beams in the headroom of their loading doors.
	if location.begins_with(STATION):
		room_meshes = room_meshes.filter(func(part: Piece) -> bool: return part.placement_bounds.has_volume())
		wall_shapes.clear()
	for door: Rules.Doorway in doors:
		_audit_door(room, door, room_meshes, wall_shapes, furniture)


func _mount_surface(data: PoiFurniturePlacement, bounds: AABB, room: Rules.RoomGeometry) -> bool:
	if Rules.requires_floor(data) and absf(bounds.end.y - room.floor_y) <= CONTACT:
		return true
	if data.type == PoiFurniturePlacement.Type.CEILING_HUNG and absf(bounds.position.y - room.ceiling_y) <= CONTACT:
		return true
	return Rules.requires_wall(data) and bounds.size.y > minf(bounds.size.x, bounds.size.z)


func _audit_support(room: PoiRoom, meshes: Array[Piece]) -> void:
	var edges: Array[Array] = []
	for i in meshes.size(): edges.append([])
	for i in meshes.size():
		for j in range(i + 1, meshes.size()):
			if _touches(meshes[i], meshes[j]):
				edges[i].append(j)
				edges[j].append(i)
	var supported := _grounded(meshes, edges, false)
	var thin_supported := _grounded(meshes, edges, true)
	for i in meshes.size():
		if supported.has(i) or meshes[i].hangs_freely: continue
		var part := meshes[i]
		var detail := "contact chain uses a support narrower than %.0f mm" % (MIN_SUPPORT_WIDTH * 1000)
		if not thin_supported.has(i): detail = "no measured contact chain to the room foundation"
		_add("support", part.node, room, detail)


func _grounded(meshes: Array[Piece], edges: Array[Array], allow_thin: bool) -> Dictionary:
	var seen := {}
	var queue: Array[int] = []
	for i in meshes.size():
		if meshes[i].grounded:
			seen[i] = true
			queue.append(i)
	var next := 0
	while next < queue.size():
		var index := queue[next]
		next += 1
		if meshes[index].thin and not allow_thin: continue
		for adjacent: int in edges[index]:
			if seen.has(adjacent): continue
			seen[adjacent] = true
			queue.append(adjacent)
	return seen


func _touches(a: Piece, b: Piece) -> bool:
	if not a.bounds.grow(CONTACT).intersects(b.bounds): return false
	if a.shape is BoxShape3D: return _box_touches(a, b)
	if b.shape is BoxShape3D: return _box_touches(b, a)
	return _samples_touch(a, b) or _samples_touch(b, a)


func _box_touches(box: Piece, other: Piece) -> bool:
	var inflated := BoxShape3D.new()
	inflated.size = box.shape.size * box.pose.basis.get_scale().abs() + Vector3.ONE * (2 * CONTACT)
	var pose := Transform3D(box.pose.basis.orthonormalized(), box.pose.origin)
	_set_body(_target, [other])
	return not _intersections(inflated, pose).is_empty()


func _samples_touch(a: Piece, b: Piece) -> bool:
	_set_body(_target, [b])
	var near := b.bounds.grow(CONTACT)
	for point in a.samples:
		if near.has_point(point) and not _intersections(_sphere, Transform3D(Basis.IDENTITY, point)).is_empty():
			return true
	return false


func _audit_overlaps(room: PoiRoom, furniture: Dictionary, shell: Array[Piece]) -> void:
	var models := furniture.keys()
	for i in models.size():
		var model: Node3D = models[i]
		var shapes: Array[Piece] = furniture[model]
		for j in range(i + 1, models.size()):
			var other: Node3D = models[j]
			var depth := _penetration(shapes, furniture[other])
			if depth > PENETRATION:
				_add("overlap", model, room, "%s and %s overlap %.3f m" % [_path(room, model), _path(room, other), depth], false)
		for wall in shell:
			var depth := _penetration(shapes, [wall])
			if depth > PENETRATION:
				_add("shell-overlap", model, room, "%s overlaps %s by %.3f m" % [_path(room, model), _path(room, wall.node), depth], false)


func _penetration(a: Array[Piece], b: Array[Piece]) -> float:
	var depth := 0.0
	for x in a:
		for y in b:
			if not x.bounds.intersects(y.bounds): continue
			var overlap := x.bounds.intersection(y.bounds).size
			var bounds_depth := minf(overlap.x, minf(overlap.y, overlap.z))
			var query_part := x
			var target_part := y
			if x.shape is ConcavePolygonShape3D:
				if y.shape is ConcavePolygonShape3D:
					# Use a conservative occupied envelope when both colliders are triangle surfaces.
					depth = maxf(depth, bounds_depth)
					continue
				query_part = y
				target_part = x
			_set_body(_target, [target_part])
			_query.shape = query_part.shape
			_query.transform = query_part.pose
			var points := _world.direct_space_state.collide_shape(_query, 8)
			for i in range(0, points.size(), 2):
				depth = maxf(depth, minf(bounds_depth, points[i].distance_to(points[i + 1])))
	return depth


func _audit_door(room: PoiRoom, door: Rules.Doorway, meshes: Array[Piece], shell: Array[Piece], furniture: Dictionary) -> void:
	var clearance := door.volume(PENETRATION)
	var box := BoxShape3D.new()
	box.size = clearance.size
	var pose := door.pose * Transform3D(Basis.IDENTITY, clearance.get_center())
	var bounds := door.pose * clearance
	var solids: Array[Piece] = shell.duplicate()
	for shapes: Array[Piece] in furniture.values(): solids.append_array(shapes)
	var parts := solids.duplicate()
	for part in meshes:
		if part.placement_bounds.has_volume() and not bounds.intersects(part.placement_bounds.grow(PENETRATION)):
			continue
		if Rules.occupies_doorway(part.bounds.end.y - door.pose.origin.y, false, ANKLE_HEIGHT):
			parts.append(part)
	for part in parts:
		if not bounds.intersects(part.bounds): continue
		_set_body(_target, [part])
		if not _intersections(box, pose).is_empty():
			_add("door", part.node, room, "enters %s clearance volume" % door.id)


func _audit_model(model: Node3D, room: Node3D) -> void:
	var asset := model.scene_file_path
	if asset.is_empty(): asset = room.scene_file_path + ":" + str(room.get_path_to(model))
	if not model.scale.is_equal_approx(Vector3.ONE):
		_add("scale", model, room, "root scale %s" % model.scale)
	if _checked_models.has(asset): return
	_checked_models[asset] = true
	var pose := model.global_transform.affine_inverse()
	# Leaked water lies on the floor below a wall fixture. It is not part of the model.
	var meshes: Array[Piece] = _meshes(model, pose).filter(func(part: Piece) -> bool: return not part.node is BunkerPuddle)
	var shapes := _shapes(model, pose)
	var bounds := _bounds(meshes)
	var bottom_centre := Vector3(bounds.get_center().x, bounds.position.y, bounds.get_center().z)
	var old_scope := _scope
	_scope = asset

	var data := Rules.data_for(model)
	if asset.begins_with(FURNITURE_DIR + "/") or model is BunkerCache:
		if data == null or not data.is_valid():
			_add("placement-data", model, model, "missing or invalid furniture placement resource")
		elif not data.bounds.grow(PENETRATION).encloses(bounds) or not bounds.grow(PENETRATION).encloses(data.bounds):
			_add("placement-data", model, model, "placement bounds differ from measured visual bounds")
		else:
			_audit_loot_slots(model, data, shapes)
	var origin := (model as Item).get_floor_placement_origin() if model is Item else Vector3.ZERO
	if meshes.is_empty():
		_add("visual", model, model, "no visible mesh")
	elif bottom_centre.distance_to(origin) > ORIGIN_TOLERANCE:
		_add("origin", model, model, "placement origin %s differs from visual bottom centre %s" %
			[origin, bottom_centre.snapped(Vector3.ONE * 0.001)])
	if shapes.is_empty():
		_add("collision", model, model, "no enabled physical collision shapes")
	elif not meshes.is_empty():
		_compare_surfaces(model, meshes, shapes)
	_scope = old_scope


func _audit_loot_slots(model: Node3D, data: PoiFurniturePlacement, shapes: Array[Piece]) -> void:
	if data.loot_slots.is_empty(): return
	_set_body(_target, shapes)
	var box := BoxShape3D.new()
	_ray.collision_mask = 1
	for index in data.loot_slots.size():
		var slot := data.loot_slots[index]
		var base := slot.get_center()
		base.y = slot.position.y
		_ray.from = base + Vector3.UP * PENETRATION
		_ray.to = base - Vector3.UP * PENETRATION
		box.size = slot.size - Vector3.ONE * (2.0 * PENETRATION)
		if (_world.direct_space_state.intersect_ray(_ray).is_empty()
				or not _intersections(box, Transform3D(Basis.IDENTITY, slot.get_center())).is_empty()):
			_add("placement-data", model, model, "loot slot %d needs a clear envelope on a solid surface" % index)


func _compare_surfaces(model: Node3D, meshes: Array[Piece], shapes: Array[Piece]) -> void:
	_set_body(_target, shapes)
	_set_body(_visual, meshes)
	# Convex rigid-body pieces approximate small recesses and edge bevels.
	# Measure nearby geometry in 3D so a ray grazing a bevel doesn't report
	# the full thickness of the item as the discrepancy.
	var item_tolerance := minf(COLLISION_TOLERANCE, _bounds(meshes).size.length() * 0.06)
	var contact_probe := SphereShape3D.new()
	contact_probe.radius = item_tolerance
	var bounds := _bounds(meshes).merge(_bounds(shapes)).grow(COLLISION_TOLERANCE)
	var max_gap := 0.0
	var mesh_only := 0
	var shape_only := 0
	var total := 0
	for axis in 3:
		var u := (axis + 1) % 3
		var v := (axis + 2) % 3
		# Just off the cell centres, so that no ray grazes a face that lies on the grid.
		for i in RAY_GRID:
			for j in RAY_GRID:
				var from := bounds.position
				from[u] += bounds.size[u] * (i + 0.507) / RAY_GRID
				from[v] += bounds.size[v] * (j + 0.507) / RAY_GRID
				var to := from
				to[axis] = bounds.end[axis]
				for reverse in [false, true]:
					_ray.from = to if reverse else from
					_ray.to = from if reverse else to
					_ray.collision_mask = 1
					var shape_hit := _world.direct_space_state.intersect_ray(_ray)
					_ray.collision_mask = 2
					var mesh_hit := _world.direct_space_state.intersect_ray(_ray)
					if mesh_hit.is_empty() and shape_hit.is_empty(): continue
					total += 1
					if model is Item:
						if _misses_surface(mesh_hit, shape_hit, contact_probe, 1): mesh_only += 1
						if _misses_surface(shape_hit, mesh_hit, contact_probe, 2): shape_only += 1
					elif shape_hit.is_empty(): mesh_only += 1
					elif mesh_hit.is_empty(): shape_only += 1
					else: max_gap = maxf(max_gap, shape_hit.position.distance_to(mesh_hit.position))
	if max_gap > COLLISION_TOLERANCE or mesh_only > 0 or shape_only > 0:
		_add("collision", model, model, "%d sampled rays, %d visual only, %d collision only, paired gap max %.3f m" %
			[total, mesh_only, shape_only, max_gap])


func _misses_surface(hit: Dictionary, other: Dictionary, probe: SphereShape3D, mask: int) -> bool:
	if hit.is_empty() or (not other.is_empty() and hit.position.distance_to(other.position) <= probe.radius):
		return false
	_query.collision_mask = mask
	var missing := _intersections(probe, Transform3D(Basis.IDENTITY, hit.position)).is_empty()
	_query.collision_mask = 1
	return missing


func _meshes(owner: Node3D, relative: Transform3D) -> Array[Piece]:
	var nodes := owner.find_children("*", "MeshInstance3D", true, false)
	if owner is MeshInstance3D: nodes.push_front(owner)
	var parts: Array[Piece] = []
	for node: MeshInstance3D in nodes:
		if not node.is_visible_in_tree() or node.is_queued_for_deletion(): continue
		if node.mesh == null or node.mesh.get_surface_count() == 0:
			_add("visual", node, owner, "visible node has no mesh surfaces")
			continue
		var mesh := node.mesh
		if not _mesh_cache.has(mesh):
			var faces := mesh.get_faces()
			var shape: Shape3D
			if mesh is BoxMesh:
				shape = BoxShape3D.new()
				shape.size = mesh.size
			elif not faces.is_empty():
				var triangles := mesh.create_trimesh_shape()
				triangles.backface_collision = true
				shape = triangles
			var samples := {}
			for i in range(0, faces.size(), 3):
				for point in [faces[i], faces[i + 1], faces[i + 2], (faces[i] + faces[i + 1] + faces[i + 2]) / 3]:
					samples[point] = true
			_mesh_cache[mesh] = [shape, PackedVector3Array(samples.keys())]
		var cached: Array = _mesh_cache[mesh]
		if cached[0] == null:
			_add("visual", node, owner, "mesh has no triangle geometry")
			continue
		var part := Piece.new()
		part.node = node
		part.pose = relative * node.global_transform
		part.shape = cached[0]
		part.samples = part.pose * cached[1]
		part.bounds = AABB(part.samples[0], Vector3.ZERO)
		for point in part.samples: part.bounds = part.bounds.expand(point)
		var size := mesh.get_aabb().size * part.pose.basis.get_scale().abs()
		var dimensions := [size.x, size.y, size.z]
		dimensions.sort()
		part.support_width = dimensions[1]
		part.thin = part.support_width < MIN_SUPPORT_WIDTH
		parts.append(part)
	return parts


func _shapes(owner: Node3D, relative: Transform3D) -> Array[Piece]:
	var parts: Array[Piece] = []
	for node: CollisionShape3D in owner.find_children("*", "CollisionShape3D", true, false):
		if node.disabled or node.shape == null or not node.get_parent() is PhysicsBody3D: continue
		if node.get_parent().collision_layer == 0: continue
		var part := Piece.new()
		part.node = node
		part.pose = relative * node.global_transform
		part.shape = node.shape
		part.bounds = part.pose * node.shape.get_debug_mesh().get_aabb()
		parts.append(part)
	return parts


func _check_geometry_queries() -> void:
	# Parallel rotated boxes with overlapping AABBs must only register when
	# their actual shapes intersect. Both tests use the production audit path.
	var box := BoxShape3D.new()
	box.size = Vector3(2, 0.2, 0.2)
	var a := Piece.new()
	a.shape = box
	a.pose = Transform3D(Basis(Vector3.UP, PI / 4), Vector3.ZERO)
	a.bounds = a.pose * AABB(-box.size / 2, box.size)
	var b := Piece.new()
	b.shape = box
	b.pose = a.pose.translated(a.pose.basis.z * 0.3)
	b.bounds = b.pose * AABB(-box.size / 2, box.size)
	if not a.bounds.intersects(b.bounds) or _penetration([a], [b]) > 0.0:
		_error("Geometry probe expected disjoint shapes with overlapping bounds")
	b.pose = a.pose.translated(a.pose.basis.z * 0.1)
	b.bounds = b.pose * AABB(-box.size / 2, box.size)
	if absf(_penetration([a], [b]) - 0.1) > PENETRATION:
		_error("Geometry probe did not measure the known 0.1 m overlap")


func _check_placement_rules() -> void:
	var room := Rules.RoomGeometry.new()
	room.footprint = Vector2(6, 6)
	room.ceiling_y = 3.0
	var door_pose := Transform3D(Basis.IDENTITY, Vector3(0, 0, -3))
	room.doorways.append(Rules.Doorway.new("test", door_pose, Vector2(1.0, 2.0)))
	var data := PoiFurniturePlacement.new()
	data.bounds = AABB(Vector3(-0.5, 0, -0.25), Vector3(1, 1.5, 0.5))
	data.front_clearance = 0.75
	data.row_spacing = 0.2
	if not Rules.placement_issues(data, Transform3D.IDENTITY, room, CONTACT, PENETRATION, FACING_TOLERANCE).is_empty():
		_error("Placement probe rejected a supported, unobstructed table")
	var raised := Transform3D(Basis.IDENTITY, Vector3(0, 0.1, -2))
	var issues := Rules.placement_issues(data, raised, room, CONTACT, PENETRATION, FACING_TOLERANCE)
	if not ("floor-gap" in issues and "door" in issues):
		_error("Placement probe missed a floating table in a doorway")
	room.obstacles.append(AABB(Vector3(-0.1, 0, 0.5), Vector3(0.2, 1, 0.2)))
	issues = Rules.placement_issues(data, Transform3D.IDENTITY, room, CONTACT, PENETRATION, FACING_TOLERANCE)
	if not "clearance" in issues or "overlap" in issues:
		_error("Placement probe missed the table's front clearance")
	if Rules.occupies_doorway(ANKLE_HEIGHT * 0.5, false, ANKLE_HEIGHT) or not Rules.occupies_doorway(0.0, true, ANKLE_HEIGHT):
		_error("Doorway probe failed to distinguish floor decor from collision")


func _body(layer: int) -> RID:
	var body := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_collision_layer(body, layer)
	PhysicsServer3D.body_set_collision_mask(body, 0)
	PhysicsServer3D.body_set_space(body, _world.space)
	return body


func _set_body(body: RID, parts: Array[Piece]) -> void:
	PhysicsServer3D.body_clear_shapes(body)
	for part in parts:
		PhysicsServer3D.body_add_shape(body, part.shape.get_rid(), part.pose)


func _intersections(shape: Shape3D, pose: Transform3D) -> Array[Dictionary]:
	_query.shape = shape
	_query.transform = pose
	return _world.direct_space_state.intersect_shape(_query, 1)


func _bounds(parts: Array[Piece]) -> AABB:
	if parts.is_empty(): return AABB()
	var merged := parts[0].bounds
	for part in parts: merged = merged.merge(part.bounds)
	return merged


func _name(node: Node) -> String:
	if node is BunkerCache: return node.cache_id
	if node is Item: return node.persistent_id
	return str(node.name)


func _path(owner: Node, node: Node) -> String:
	if owner == node: return "."
	var ancestor := node
	while ancestor != null and ancestor != owner:
		if ancestor is BunkerCache or ancestor is Item:
			var child := "" if ancestor == node else "/" + str(ancestor.get_path_to(node))
			return _name(ancestor) + child
		ancestor = ancestor.get_parent()
	var path := PackedStringArray()
	ancestor = node
	while ancestor != null and ancestor != owner:
		var label := str(ancestor.name)
		if label.begins_with("@"):
			label = "%s#%d" % [ancestor.get_class(), ancestor.get_index()]
		path.insert(0, label)
		ancestor = ancestor.get_parent()
	return "/".join(path) if ancestor == owner else str(owner.get_path_to(node))


func _add(check: String, node: Node, owner: Node, detail: String, add_path := true) -> void:
	var entry := "%s | %s | %s%s" % [check, _scope, _path(owner, node) + ": " if add_path else "", detail]
	if not _findings.has(entry): _findings[entry] = PackedStringArray()
	var locations: PackedStringArray = _findings[entry]
	if not _location in locations:
		locations.append(_location)
		_findings[entry] = locations


func _error(detail: String) -> void:
	_audit_errors += 1
	push_error(detail)
