extends RefCounted
## Compare generated content before actors or impacts can change it.

static func capture(chunk: ChunkGenerator) -> Dictionary:
	var terrain: Array = [chunk.grid.heights]
	var visual := chunk.get_node("Ground") as MeshInstance3D
	terrain.append(visual.mesh.surface_get_arrays(0))
	# var_to_bytes encodes a RefCounted as its process-local instance ID.
	# Compare the plans by value without editing the live spawn dictionaries.
	var sites: Array[Dictionary] = []
	for source in chunk.sites:
		var site := source.duplicate()
		var plan: SitePlan = source.plan
		site.plan = [plan.id, plan.world_seed, plan.definition.definition_id, plan.access, plan.state,
			plan.role, plan.building, plan.footprint, plan.center, plan.right, plan.front,
			plan.parking, plan.connection, plan.bounds]
		# Only the sliced builder caches this here. Both publish it on the building.
		site.erase("exterior_plan")
		sites.append(site)
	var sights: Array = [sites, chunk.decoration_positions]
	for child: Node3D in chunk.find_children("*", "Node3D", false, false):
		if not child.has_meta("poi_id"): continue
		sights.append([child.get_meta("poi_id"), child.transform])
		if child is ModularMegashelter:
			# The layout of the floors hangs on the plan as an object; its colliders are compared below.
			var exterior: Dictionary = child.exterior_plan.duplicate()
			exterior.erase("station")
			sights.append(exterior)
			for surface: MeshInstance3D in child.find_children("*", "MeshInstance3D", true, false):
				if surface.get_parent() == child.get_node("Visuals"):
					sights.append(surface.mesh.surface_get_arrays(0))
	var collisions: Array = []
	for collider: CollisionShape3D in chunk.find_children("*", "CollisionShape3D", true, false):
		var geometry: Array = []
		if collider.shape != null:
			geometry.append(collider.shape.get_class())
			for property in collider.shape.get_property_list():
				var key: String = property.name
				if property.usage & PROPERTY_USAGE_STORAGE and key not in ["script", "resource_path", "resource_name", "resource_local_to_scene", "resource_scene_unique_id"]:
					geometry.append([key, collider.shape.get(key)])
		var body := collider.get_parent() as CollisionObject3D
		collisions.append([collider.global_transform, collider.disabled, body.collision_layer, body.collision_mask, geometry])
	return {
		"terrain": digest(terrain),
		"sites": digest(sights),
		"collision": digest(collisions),
		"regular": navigation(chunk.navigation),
		"giant": navigation(chunk.giant_navigation),
	}

static func navigation(region: NavigationRegion3D) -> String:
	var mesh := region.navigation_mesh
	var polygons: Array[PackedInt32Array] = []
	for index in range(mesh.get_polygon_count()):
		polygons.append(mesh.get_polygon(index))
	return digest([region.transform, mesh.filter_baking_aabb, mesh.get_vertices(), polygons])

static func digest(value: Variant) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(var_to_bytes(value))
	return context.finish().hex_encode()
