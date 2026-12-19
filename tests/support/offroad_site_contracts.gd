extends RefCounted
## Shelters and camps away from the road: building, navigation, seam collision
## and the persistence of dropped Items, located by site identity.
const CONTRACTS = preload("res://tests/support/terrain_contracts.gd")
const WAIT = preload("res://tests/support/test_wait.gd")
const NAV_SURFACE = preload("res://tests/support/nav_surface_probe.gd")
const OPEN_SITES = preload("res://tests/support/open_sites.gd")
const SHELTERS := ["civilian_shelter", "courtyard_shelter"]

class SiteHost extends Node3D:
	var outdoor_sites: Dictionary = {}
	var field: WorldField
	var giant_navigation_map := RID()

static func run(tree: SceneTree, world: Node3D, check: Callable) -> void:
	_check_seam_collision(check)
	for id: String in SHELTERS + ["roadside_camp_"]:
		var site: Dictionary = {}
		var field: WorldField
		for seed_value: int in CONTRACTS.SEEDS:
			field = WorldField.new(seed_value, CONTRACTS.profile())
			site = OPEN_SITES.by_definition(field, id, 0, 20)
			if not site.is_empty(): break
		check.call(not site.is_empty(), "A sampled seed places " + id)
		if not site.is_empty(): await _check_build_and_persistence(tree, world, field, site, check)

static func _check_build_and_persistence(tree: SceneTree, world: Node3D, field: WorldField, site: Dictionary, check: Callable) -> void:
	var host := SiteHost.new()
	host.field = field
	host.set_meta("entity_domain", true)
	world.add_child(host)
	var chunk := ChunkGenerator.new()
	chunk.field = field
	chunk.key = field.tiles.at(site.building.origin, field.profile)
	host.add_child(chunk)
	chunk._build_site(site, POISpawner.new())
	check.call(chunk.get_child_count() == 1 and chunk.get_child(0).get_meta("poi_id", "") == site.id, "Wild site builder creates its asset without generated sign, stripes or walls")
	if site.definition_id in SHELTERS and chunk.get_child_count() == 1:
		var building := chunk.get_child(0) as Node3D
		_check_shelter_bounds(building, POIConfig.definition_for_site(site), check)
		await _check_shelter_navigation(tree, building, check)
	WalkInSites.activate(host, site, chunk)
	var container := WorldEntities.get_container(host)
	var definition := POIConfig.definition_for_site(site)
	check.call(host.outdoor_sites[site.id].definition_id == str(definition.definition_id) and host.outdoor_sites[site.id].content_version == definition.content_version, "Wild site activation saves the selected definition and content version: " + str(site.definition_id))
	var item := (load("res://props/battery.tscn") as PackedScene).instantiate() as Item
	container.add_child(item)
	item.global_position = site.building * Vector3(0, 1, 0)
	var identity := item.persistent_id
	var count := container.get_child_count()
	WalkInSites.activate(host, site, chunk)
	check.call(container.get_child_count() == count, "Repeated wild site activation cannot duplicate first-visit actors")
	WalkInSites.deactivate(host, site)
	var saved: Dictionary = host.outdoor_sites[site.id].duplicate(true)
	var captured := false
	for actor: Dictionary in saved.actors:
		if actor.kind == "item" and actor.state.id == identity: captured = true
	check.call(not saved.loaded and captured, "Wild site unload captures a player-dropped Item through existing spatial ownership")
	check.call(WalkInSites.validation_error({"outdoor_sites": host.outdoor_sites, "generated_keys": [chunk.key]}).is_empty(), "Wild site dormant content satisfies the checkpoint schema: " + str(site.definition_id))
	WalkInSites.activate(host, site, chunk)
	var restored := 0
	for actor in container.get_children():
		if actor is Item and actor.persistent_id == identity: restored += 1
	check.call(host.outdoor_sites[site.id].loaded and restored == 1, "Wild site revisit restores the same dropped Item exactly once")
	host.queue_free()
	await tree.process_frame

static func _check_shelter_bounds(building: Node3D, definition: PoiDefinition, check: Callable) -> void:
	var bounds := definition.building_bounds.grow(0.02)
	var inverse := building.global_transform.affine_inverse()
	var label := str(definition.definition_id)
	for mesh: MeshInstance3D in building.find_children("*", "MeshInstance3D", true, false):
		var local: AABB = (inverse * mesh.global_transform) * mesh.get_aabb()
		check.call(bounds.encloses(local), label + " mesh fits declared building bounds: " + str(mesh.name))
	for collider: CollisionShape3D in building.find_children("*", "CollisionShape3D", true, false):
		if collider.shape == null or collider.disabled: continue
		var local: AABB = (inverse * collider.global_transform) * collider.shape.get_debug_mesh().get_aabb()
		check.call(bounds.encloses(local), label + " collision fits declared building bounds: " + str(collider.name))
	for point: Marker3D in building.find_children("*", "Marker3D", true, false):
		if point is PoiLootPoint:
			check.call(definition.site_bounds.has_point(building.to_local(point.global_position)), label + " loot remains inside its persistence bounds: " + str(point.name))

static func _check_shelter_navigation(tree: SceneTree, building: Node3D, check: Callable) -> void:
	# Reuse the actual building fixture. Its slab/porches supply this bounded bake;
	# full production terrain and neighbouring chunks are covered by the seam test.
	var nav := NavigationMesh.new()
	nav.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nav.agent_height = 2.0
	nav.agent_radius = 0.5
	nav.agent_max_climb = 0.25
	nav.agent_max_slope = 40.0
	nav.cell_size = 0.25
	nav.cell_height = 0.25
	nav.detail_sample_max_error = 64.0
	var source := NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(nav, source, building)
	NavigationServer3D.bake_from_source_geometry_data(nav, source)
	var map := NavigationServer3D.map_create()
	NavigationServer3D.map_set_cell_size(map, nav.cell_size)
	NavigationServer3D.map_set_cell_height(map, nav.cell_height)
	NavigationServer3D.map_set_active(map, true)
	var region := NavigationRegion3D.new()
	region.navigation_mesh = nav
	building.add_child(region)
	region.set_navigation_map(map)
	var ready := await WAIT.until(tree, func() -> bool: return NavigationServer3D.map_get_iteration_id(map) > 0 and NavigationServer3D.map_get_closest_point_owner(map, building.global_position) == region.get_rid(), 10000, true)
	var label := str(building.get_meta("definition_id", building.name))
	check.call(ready and nav.get_polygon_count() > 0, label + " humanoid navigation bake is published")
	if ready and nav.get_polygon_count() > 0:
		var front: Vector3 = building.get_node("AccessPoints/Front").position
		var rear: Vector3 = building.get_node("AccessPoints/Rear").position
		var routes := [[front, Vector3(0, 0.2, 2)], [Vector3(0, 0.2, 2), Vector3(-4, 0.2, 2.5)], [Vector3(0, 0.2, 2), Vector3(0, 0.2, -3)], [Vector3(0, 0.2, -3), rear]]
		if building.scene_file_path.ends_with("courtyard_shelter.tscn"):
			routes = [[front, Vector3(3, 0.2, 3.5)], [Vector3(3, 0.2, 3.5), Vector3(4, 0.2, -3.5)], [Vector3(4, 0.2, -3.5), rear], [Vector3(3, 0.2, 3.5), Vector3(-1, 0.2, 3.5)], [Vector3(-1, 0.2, 3.5), Vector3(-5, 0.2, 3.5)]]
		for segment: Array in routes:
			var start := building.global_transform * (segment[0] as Vector3)
			var finish := building.global_transform * (segment[1] as Vector3)
			var nav_start := NavigationServer3D.map_get_closest_point(map, start)
			var nav_finish := NavigationServer3D.map_get_closest_point(map, finish)
			var path := NavigationServer3D.map_get_path(map, nav_start, nav_finish, true)
			var length := 0.0
			for index in range(1, path.size()): length += path[index - 1].distance_to(path[index])
			check.call(path.size() >= 2 and nav_start.distance_to(start) < 0.65 and nav_finish.distance_to(finish) < 0.65 and path[0].distance_to(start) < 0.65 and path[-1].distance_to(finish) < 0.65 and length < start.distance_to(finish) * 1.8 + 3.0, label + " entrances and furnished rooms have direct humanoid routes: %s -> %s (%.2fm, snapped %s -> %s, source %s)" % [segment[0], segment[1], length, building.to_local(nav_start), building.to_local(nav_finish), source.get_bounds()])
	region.free()
	NavigationServer3D.free_rid(map)

static func _check_seam_collision(check: Callable) -> void:
	var chunk := ChunkGenerator.new()
	chunk.field = WorldField.new(42)
	for id in ["civilian_shelter", "courtyard_shelter"]:
		var model := POIConfig.instantiate_site({"definition_id": id}, false)
		var concave: CollisionShape3D
		for shape: CollisionShape3D in model.find_children("*", "CollisionShape3D", true, false):
			if shape.shape is ConcavePolygonShape3D:
				concave = shape
				break
		check.call(concave != null, id + " has authored concave collision")
		if concave != null:
			var faces: PackedVector3Array = concave.shape.get_faces()
			var pose := concave.transform
			var ancestor: Node3D = concave.get_parent()
			while ancestor != model:
				pose = ancestor.transform * pose
				ancestor = ancestor.get_parent()
			var first := pose * faces[0]
			var offset := Transform3D(Basis.IDENTITY, Vector3(0, 0, -first.z - 1.0))
			var source := NavigationMeshSourceGeometryData3D.new()
			chunk._append_site_collision(source, model, offset, 1)
			var vertices := source.get_vertices()
			var expected := offset * first
			var found := false
			for index in range(0, vertices.size(), 3):
				var point := Vector3(vertices[index], vertices[index + 1], vertices[index + 2])
				if point.is_equal_approx(expected):
					found = true
					break
			check.call(found, id + " exports its concave triangles into the adjacent tile")
		model.free()
	chunk.free()
