extends RefCounted

class SiteHost extends Node3D:
	var field: WorldField
	var outdoor_sites := {}

static func run(tree: SceneTree, world: Node3D, check: Callable) -> void:
	_check_furniture_fit(check)
	var uses := {}
	var encounters := {}
	var fuel_rolls := {}
	# Sample stations until every furnishing use and outcome has appeared.
	for seed_value: int in [0, 1, 3, 5, 7, 11, 42, 99173, -61]:
		if uses.size() == 3 and encounters.size() == 2 and fuel_rolls.size() == 2: break
		var host := SiteHost.new()
		host.set_meta("entity_domain", true)
		host.field = WorldField.new(seed_value)
		world.add_child(host)
		var site := _first_station(host.field)
		check.call(not site.is_empty(), "Seed %d schedules a roadside fuel stop" % seed_value)
		if site.is_empty():
			host.free()
			continue
		var chunk := Node3D.new()
		host.add_child(chunk)
		var building := POISpawner.new().spawn_site(site, chunk)
		check.call(building != null, "Fuel station passes production definition and scene validation")
		if building == null:
			host.free()
			continue
		uses[building.get_node("Furnishings").get_child(0).name] = true
		var nav := POIConfig.instantiate_site(site, false)
		check.call(_collision_signature(nav) == _collision_signature(building), "Seeded live and neighbour-bake collision agree")
		nav.free()
		await tree.physics_frame
		await tree.physics_frame
		var pump := building.get_node("Collision/Structure/Dispenser") as CollisionShape3D
		# Sample in pump space because each site has its own road orientation.
		var space := building.get_world_3d().direct_space_state
		for x: float in [0.73, 0.95]:
			var start := pump.to_global(Vector3(x, 0.08, 0.4))
			var end := pump.to_global(Vector3(x, 0.08, -0.4))
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(start, end, 1))
			if x == 0.73:
				check.call(hit.get("collider") == pump.get_parent(), "The exposed dispenser hose blocks contact")
			else:
				check.call(hit.is_empty(), "The aisle beside the hose stays open")
		for marker: Marker3D in building.get_node("AccessPoints").get_children():
			var outside := marker.global_position + Vector3.UP
			var query := PhysicsRayQueryParameters3D.create(outside, outside + marker.global_basis.z * 1.8, 1)
			check.call(building.get_world_3d().direct_space_state.intersect_ray(query).is_empty(), "Door opens through the shell at " + str(marker.name))
		WalkInSites.activate(host, site, chunk)
		var container := WorldEntities.get_container(host)
		var remaining: Array[String] = []
		var enemy_count := 0
		var has_fuel := false
		for actor in container.get_children():
			if actor is BarrelMan:
				enemy_count += 1
				actor.free()
			elif actor.scene_file_path == "res://props/gas_can.tscn":
				has_fuel = true
				actor.free()
			else:
				remaining.append(actor.scene_file_path)
		encounters[enemy_count] = true
		fuel_rolls[has_fuel] = true
		check.call(enemy_count <= 1 and "res://props/oil_barrel.tscn" in remaining, "Yard has an ordinary barrel and at most one disguised enemy")
		WalkInSites.deactivate(host, site)
		check.call(container.get_child_count() == 0, "Retired fuel stop releases live actors")
		WalkInSites.activate(host, site, chunk)
		var restored: Array[String] = []
		for actor in container.get_children(): restored.append(actor.scene_file_path)
		remaining.sort()
		restored.sort()
		check.call(restored == remaining, "Revisiting retains remaining stock and keeps cleared fuel and enemies absent")
		host.free()
	check.call(uses.size() == 3 and encounters.size() == 2 and fuel_rolls.size() == 2,
		"Sampled roadside fuel stops cover three uses and both encounter/fuel outcomes")

static func _check_furniture_fit(check: Callable) -> void:
	var scene := preload("res://world/roadside_pois/mile_end/station.tscn")
	var checked := {}
	for seed_value in 64:
		var building := scene.instantiate()
		building.configure(seed_value, false)
		var layout: Node3D = building.get_node("Furnishings").get_child(0)
		if layout.name in [&"Store", &"Workshop"]:
			var walls := building.find_children("BlockWall*", "CollisionShape3D", true, false)
			var span: float = absf(walls[0].position.x - walls[1].position.x)
			var variant := [layout.name, span]
			if not checked.has(variant):
				checked[variant] = true
				var shelf := layout.name == &"Store"
				var parts := layout.find_children("RetailShelf*" if shelf else "Tabletop*", "CollisionShape3D", true, false)
				check.call(not parts.is_empty(), "Mile End %s has solid furniture surfaces" % layout.name)
				for part: CollisionShape3D in parts:
					var part_box: AABB = part.transform * AABB(-part.shape.size * 0.5, part.shape.size)
					for wall: CollisionShape3D in walls:
						var wall_box: AABB = wall.transform * AABB(-wall.shape.size * 0.5, wall.shape.size)
						var clear := part_box.end.x <= wall_box.position.x if wall.position.x > 0.0 else part_box.position.x >= wall_box.end.x
						check.call(clear, "Mile End %s furniture stays inside the %.2f m shop" % [layout.name, span])
				var stock := layout.get_node("ShelfStock" if shelf else "BenchParts") as Marker3D
				if not parts.is_empty():
					var surface: CollisionShape3D = parts[-1]
					var offset := (stock.position - surface.position).abs()
					var size: Vector3 = surface.shape.size
					check.call(offset.x < size.x * 0.5 and offset.z < size.z * 0.5,
						"Mile End %s marker is above its solid furniture" % layout.name)
		building.free()
		if checked.size() == 4: break
	check.call(checked.size() == 4, "Both shop widths cover shelf and workbench placement")


static func _first_station(field: WorldField) -> Dictionary:
	return preload("res://tests/support/open_sites.gd").by_definition(field, "mile_end", 0, 30)

static func _collision_signature(building: Node3D) -> Dictionary:
	var shapes := {}
	for shape: CollisionShape3D in building.find_children("*", "CollisionShape3D", true, false):
		shapes[building.get_path_to(shape)] = [shape.transform, shape.shape.size]
	return shapes
