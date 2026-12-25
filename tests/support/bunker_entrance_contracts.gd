extends RefCounted
## The bunker entrance is drawn from its site seed. Every roll must keep the way
## to the door open, the door in reach from the return point and its collision
## equal to the copy that neighbouring tiles bake from.
const SITES = preload("res://tests/support/seeded_site_contracts.gd")
const SEEDS := [1, 2, 3, 5, 6, 8, 9, 42]


static func run(tree: SceneTree, world: Node3D, check: Callable) -> void:
	var ground := StaticBody3D.new()
	var plate := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80, 1, 80)
	plate.shape = box
	plate.position.y = -0.5
	ground.add_child(plate)
	world.add_child(ground)
	var shapes := {}
	for id: String in POIConfig.GENERATION_IDS:
		check.call(POIConfig.definition(StringName(id)).scene_path.ends_with("bunker_entrance.tscn"), id + " uses the seeded entrance")
	var definition := POIConfig.definition(&"maintenance")
	for seed_value: int in SEEDS:
		var label := "bunker entrance seed %d: " % seed_value
		var site := {"definition_id": "maintenance", "seed": seed_value}
		var building := POIConfig.instantiate_site(site, true) as BunkerEntrance
		check.call(definition.validate_scene(building).is_empty(), label + "scene contract " + str(definition.validate_scene(building)))
		var issues: Array = building.kit.validate()
		check.call(issues.is_empty(), label + "geometry " + str(issues.slice(0, 3)))
		world.add_child(building)
		await tree.physics_frame
		await tree.physics_frame
		SITES._check_bounds(building, definition, label, check)
		var signature := _collision(building)
		shapes[signature.hash()] = true
		var bare := POIConfig.instantiate_site(site, false)
		check.call(_collision(bare) == signature, label + "neighbour tiles bake the same collision")
		check.call(bare.find_children("*", "VisualInstance3D", true, false).is_empty(), label + "the collision copy draws nothing")
		bare.free()
		check.call(building.has_node("Visuals/Lamp"), label + "a lamp marks the door")
		_check_approach(building, label, check)
		_check_navigation(building, ground, label, check)
		building.free()
		await tree.physics_frame
	check.call(shapes.size() == SEEDS.size(), "Bunker entrances vary with their seed")
	ground.free()


static func _collision(building: Node3D) -> Array:
	var result := SITES._collision(building)
	for shape: CollisionShape3D in building.find_children("*", "CollisionShape3D", true, false):
		if shape.shape is ConcavePolygonShape3D: result.append(shape.shape.get_faces())
	return result


## A player walks straight in from the lot, stops at the return point and has
## the door under the crosshair.
static func _check_approach(building: BunkerEntrance, label: String, check: Callable) -> void:
	var space := building.get_world_3d().direct_space_state
	var body := CapsuleShape3D.new()
	body.radius = SITES.BODY_RADIUS
	body.height = SITES.BODY_HEIGHT
	var target: Vector3 = building.get_node("ReturnPoint").global_position
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = body
	query.collision_mask = 1
	query.transform = Transform3D(Basis.IDENTITY, Vector3(0, 0.06 + SITES.BODY_HEIGHT * 0.5, 14))
	query.motion = Vector3(0, 0, target.z - 14)
	check.call(space.cast_motion(query)[0] >= 0.999, label + "the straight way in is open")
	query.transform.origin.z = target.z
	query.motion = Vector3.ZERO
	check.call(space.intersect_shape(query, 1).is_empty(), label + "the return point stands clear")
	var eye := target + Vector3.UP * 1.6
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, eye + Vector3.FORWARD * 2.5))
	check.call(hit.get("collider") == building.get_node("Entrance"), label + "the door is in reach from the return point")
	var above := Vector3(-3, 12, -2)
	hit = space.intersect_ray(PhysicsRayQueryParameters3D.create(above, above + Vector3.DOWN * 14))
	check.call(not hit.is_empty() and hit.position.y > 2.0, label + "the mound is solid ground")


static func _check_navigation(building: BunkerEntrance, ground: Node3D, label: String, check: Callable) -> void:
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
	var buried := []
	for v in nav.get_vertices():
		if Geometry2D.is_point_in_polygon(Vector2(v.x, v.z), building._cut): continue
		# The alcove in front of the leaf lies under the turf but is the way in.
		if absf(v.x) < BunkerEntrance.DOOR.x * 0.5 and v.z > building.get_node("Entrance").position.z: continue
		if building._mound(v.x, v.z) - v.y > 1.0: buried.append(v)
	check.call(buried.is_empty(), label + "no walkable floor inside the mound " + str(buried.slice(0, 3)))
