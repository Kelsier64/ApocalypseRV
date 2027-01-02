extends RefCounted
## Ways on foot through a relay station built on its own, from a yard laid before its door.
const Wait := preload("res://tests/support/test_wait.gd")
var front := Vector3.ZERO ## In the front yard, before the pedestrian door. In the building, like everything here.
var _station: ModularMegashelter
var _map: RID


## Before the physics frames that a caller waits for.
func lay_yard(station: ModularMegashelter) -> void:
	_station = station
	var plan := station.exterior_plan
	front = Vector3(plan.access_point.x + StationLayout.ENTRY_X, 0.1, plan.depth * 0.5 + 10.0)
	var yard := StaticBody3D.new()
	var ground := CollisionShape3D.new()
	ground.shape = BoxShape3D.new()
	ground.shape.size = Vector3(30, 1, 30)
	ground.position = Vector3(plan.access_point.x, -0.5, plan.depth * 0.5 + 16.0)
	yard.add_child(ground)
	station.add_child(yard)


## Doors count as open: whoever comes through pushes them.
func bake() -> RID:
	for leaf: CollisionObject3D in _station.floors.find_children("Leaf", "CollisionObject3D", true, false): leaf.collision_layer = 0
	var mesh := NavigationMesh.new()
	mesh.agent_radius = 0.5
	mesh.agent_height = 2.0
	mesh.agent_max_climb = 0.25
	mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	mesh.geometry_collision_mask = 1
	var source := NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(mesh, source, _station)
	NavigationServer3D.bake_from_source_geometry_data(mesh, source)
	var region := NavigationRegion3D.new()
	region.navigation_mesh = mesh
	_station.add_child(region)
	_map = region.get_navigation_map()
	return _map


func ready(tree: SceneTree) -> bool:
	var at := _station.to_global(front)
	return await Wait.until(tree, func() -> bool: return NavigationServer3D.map_get_closest_point(_map, at).distance_to(at) < 1.0, 20000, true)


## How far from a place in the building the way there ends.
func short_of(place: Vector3) -> float:
	place = _station.to_global(place)
	var path := NavigationServer3D.map_get_path(_map, _station.to_global(front), place, true)
	if path.is_empty() or absf(path[-1].y - place.y) > 1.2: return INF
	return (path[-1] - place).slide(Vector3.UP).length()
