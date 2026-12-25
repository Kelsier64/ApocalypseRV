extends RefCounted
## Sheds, checkpoints and freight sites assemble themselves from their seed.
## Every roll must keep its supplies supported and reachable, its markers clear
## and its collision equal to the copy that neighbouring tiles bake from.
const WAIT = preload("res://tests/support/test_wait.gd")
const SEEDS := [1, 4, 7, 42]
## Horizontal distance from which a standing player can take a supply.
const REACH := 1.7
const BODY_RADIUS := 0.4
const BODY_HEIGHT := 1.8


static func run(tree: SceneTree, world: Node3D, check: Callable, seeds: Array = SEEDS) -> void:
	var bulky: Array[AABB] = []
	for path: String in ScavengeLoot.BULKY_SALVAGE:
		var cargo := (load(path) as PackedScene).instantiate() as Item
		bulky.append(cargo.get_placement_bounds())
		cargo.free()
	var ground := StaticBody3D.new()
	var plate := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80, 1, 80)
	plate.shape = box
	plate.position.y = -0.5
	ground.add_child(plate)
	world.add_child(ground)
	var checked := 0
	for definition: PoiDefinition in POIConfig.DEFINITIONS:
		if definition.exterior != PoiDefinition.Exterior.SEEDED or definition.kind != PoiDefinition.Kind.WALK_IN: continue
		var shapes := {}
		for seed_value: int in seeds:
			var label := "%s seed %d: " % [definition.definition_id, seed_value]
			var site := {"definition_id": str(definition.definition_id), "seed": seed_value}
			var building := POIConfig.instantiate_site(site, true)
			check.call(definition.validate_scene(building).is_empty(), label + "scene contract")
			var issues: Array = building.kit.validate()
			check.call(issues.is_empty(), label + "geometry " + str(issues.slice(0, 3)))
			world.add_child(building)
			await tree.physics_frame
			await tree.physics_frame
			_check_bounds(building, definition, label, check)
			var signature := _collision(building)
			shapes[signature.hash()] = true
			var bare := POIConfig.instantiate_site(site, false)
			check.call(_collision(bare) == signature, label + "neighbour tiles bake the same collision")
			bare.free()
			_check_markers(building, label, check)
			_check_supplies(building, bulky, label, check)
			await _check_routes(tree, world, building, ground, label, check)
			building.free()
			await tree.physics_frame
			checked += 1
		check.call(shapes.size() == seeds.size(), str(definition.definition_id) + " varies with its seed")
	check.call(checked > 0, "The catalog holds seeded sites")
	ground.free()


static func _collision(building: Node3D) -> Array:
	var result := []
	for shape: CollisionShape3D in building.find_children("*", "CollisionShape3D", true, false):
		var pose := shape.transform
		var node := shape.get_parent()
		while node != building:
			if node is Node3D: pose = node.transform * pose
			node = node.get_parent()
		result.append([pose, shape.shape.size if shape.shape is BoxShape3D else str(shape.shape.get_class())])
	return result


static func _check_bounds(building: Node3D, definition: PoiDefinition, label: String, check: Callable) -> void:
	var bounds := definition.building_bounds.grow(0.02)
	for mesh: MeshInstance3D in building.find_children("*", "MeshInstance3D", true, false):
		var local: AABB = mesh.global_transform * mesh.get_aabb()
		check.call(bounds.encloses(local), label + "%s fits the declared bounds: %s" % [mesh.name, local])


static func _check_markers(building: Node3D, label: String, check: Callable) -> void:
	var body := CapsuleShape3D.new()
	body.radius = BODY_RADIUS
	body.height = BODY_HEIGHT
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = body
	query.collision_mask = 1
	var markers := building.get_node("AccessPoints").get_children() + building.get_node("EnemySpawns").get_children()
	if building.has_node("BarrelDecoy"): markers.append(building.get_node("BarrelDecoy"))
	for marker: Marker3D in markers:
		var at := marker.global_position
		query.transform = Transform3D(Basis.IDENTITY, Vector3(at.x, 0.05 + BODY_HEIGHT * 0.5, at.z))
		check.call(building.get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty(), label + "%s stands clear at %s" % [marker.name, at])


static func _check_supplies(building: Node3D, bulky: Array[AABB], label: String, check: Callable) -> void:
	var space := building.get_world_3d().direct_space_state
	var ball := SphereShape3D.new()
	ball.radius = 0.25
	var room := PhysicsShapeQueryParameters3D.new()
	room.shape = ball
	room.collision_mask = 1
	for point: PoiLootPoint in building.get_node("LootSpawns").get_children():
		var at := point.global_position
		room.transform = Transform3D(Basis.IDENTITY, at)
		check.call(space.intersect_shape(room, 1).is_empty(), label + "%s drops into open space at %s" % [point.name, at])
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(at, at + Vector3.DOWN * (building.DROP + 0.15), 1))
		check.call(not hit.is_empty(), label + "%s has a surface below %s" % [point.name, at])
		if not point.large_salvage_floor_offset.is_finite(): continue
		for bounds in bulky:
			check.call(not WalkInSites._salvage_floor_pose(point, bounds).is_empty(), label + "%s holds bulky salvage beside %s" % [point.name, at])


static func _check_routes(tree: SceneTree, world: Node3D, building: Node3D, ground: Node3D, label: String, check: Callable) -> void:
	var nav := NavigationMesh.new()
	nav.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nav.agent_height = 2.0
	nav.agent_radius = 0.5
	nav.agent_max_climb = 0.25
	nav.agent_max_slope = 40.0
	nav.cell_size = 0.25
	nav.cell_height = 0.25
	var source := NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(nav, source, building)
	var floor_source := NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(nav, floor_source, ground)
	source.merge(floor_source)
	NavigationServer3D.bake_from_source_geometry_data(nav, source)
	var map := NavigationServer3D.map_create()
	NavigationServer3D.map_set_cell_size(map, nav.cell_size)
	NavigationServer3D.map_set_cell_height(map, nav.cell_height)
	NavigationServer3D.map_set_active(map, true)
	var region := NavigationRegion3D.new()
	region.navigation_mesh = nav
	world.add_child(region)
	region.set_navigation_map(map)
	var ready: bool = await WAIT.until(tree, func() -> bool: return NavigationServer3D.map_get_iteration_id(map) > 0 and NavigationServer3D.map_get_closest_point_owner(map, Vector3.ZERO) == region.get_rid(), 10000, true)
	check.call(ready, label + "walking navigation is published")
	var start: Vector3 = building.get_node("AccessPoints/Front").global_position
	var goals: Array[Marker3D] = []
	goals.assign(building.get_node("LootSpawns").get_children())
	for goal in goals:
		var supply: Vector3 = goal.global_position - Vector3.UP * building.DROP
		var path := NavigationServer3D.map_get_path(map, start, supply, true)
		var end := path[-1] if not path.is_empty() else Vector3.INF
		var flat := Vector2(end.x - supply.x, end.z - supply.z).length()
		check.call(flat < REACH and absf(end.y - supply.y) < 1.4, label + "%s at %s is within reach on foot, nearest %s" % [goal.name, supply, end])
	region.free()
	NavigationServer3D.free_rid(map)
