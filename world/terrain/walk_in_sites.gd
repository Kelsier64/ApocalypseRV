extends RefCounted
class_name WalkInSites
## Current outdoor sites: roadside forecourt, authored footprint and dormant loose actors.
static var _bulky_bounds := AABB()
static func configure(site: Dictionary, definition_id: String) -> void:
	site.kind = "walk_in"
	site.definition_id = definition_id
	var definition := POIConfig.definition(StringName(definition_id))
	site.title = definition.display_name
	var side: float = site.side
	# Front (+Z) faces the road. The RV parks across the open forecourt.
	site.building = Transform3D(Basis.looking_at(site.road.basis.x * side), site.road * Vector3(side * 49, 0, 0))
	site.frame = Transform3D(site.road.basis, site.road * Vector3(side * 33, 0, 0))
	site.bounds = (site.building * definition.site_bounds).grow(5.0)
	site.bounds = site.bounds.expand(site.road * Vector3(side * 8, -3, -23))
	site.bounds = site.bounds.expand(site.road * Vector3(side * 8, 12, 23))
	site.walls = []
	site.landmark = site.building * Vector3(-14, 8, 13)

static func footprint_radius(definition_id: String) -> float:
	# Bound the footprint from the road anchor for either side and every heading.
	# Roadside entrances use the same building pose and fit inside this envelope.
	var site := {"road": Transform3D.IDENTITY, "side": 1.0}
	configure(site, definition_id)
	var bounds: AABB = site.bounds
	return Vector2(maxf(absf(bounds.position.x), absf(bounds.end.x)),
		maxf(absf(bounds.position.z), absf(bounds.end.z))).length()

static func court_distance(point: Vector3, site: Dictionary) -> float:
	var local: Vector3 = site.building.affine_inverse() * point
	var bounds: AABB = POIConfig.definition(site.definition_id).site_bounds
	# Three metres beyond the asset specification support rear/side circulation.
	var center := bounds.get_center()
	var q := Vector2(absf(local.x - center.x) - bounds.size.x * 0.5 - 3, absf(local.z - center.z) - bounds.size.z * 0.5 - 3)
	var yard := Vector2(maxf(q.x, 0), maxf(q.y, 0)).length()
	var road_local: Vector3 = site.road.affine_inverse() * point
	var drive := Vector2(absf(road_local.x - float(site.side) * 16.5) - 16.5, absf(road_local.z) - 20)
	return minf(yard, Vector2(maxf(drive.x, 0), maxf(drive.y, 0)).length())

## The live floor probes can touch either side of a band seam. Keep those
## bands available even when the site is at the edge of the streaming window.
static func salvage_support_keys(building: Node3D, layout: ChunkLayout, profile: WorldProfile) -> Array[Vector2i]:
	var keys: Array[Vector2i] = []
	for marker in building.find_children("*", "Marker3D", true, false):
		if not marker is PoiLootPoint or not marker.large_salvage_floor_offset.is_finite(): continue
		var floor_pose: Transform3D = marker.global_transform.translated_local(marker.large_salvage_floor_offset)
		# This footprint covers every bulky roll at the marker, including the
		# clearance box and the four inset floor rays.
		if _bulky_bounds.size == Vector3.ZERO:
			for path in ScavengeLoot.BULKY_SALVAGE:
				var cargo := load(path).instantiate() as Item
				_bulky_bounds = _bulky_bounds.merge(cargo.get_placement_bounds())
				cargo.free()
		var bounds := floor_pose * _bulky_bounds
		for key in layout.covering(bounds, profile):
			if key not in keys: keys.append(key)
	return keys

static func activate(generator: Node, site: Dictionary, chunk: Node) -> void:
	var container := WorldEntities.get_container(generator)
	if generator.outdoor_sites.has(site.id):
		var saved: Dictionary = generator.outdoor_sites[site.id]
		if saved.loaded: return
		var restored: Array = []
		for actor in saved.actors: restored.append(WorldActorSnapshot.restore(actor, container))
		WorldActorSnapshot.restore_supports(saved.actors, restored, WorldActorSnapshot.domain(generator))
		saved.actors = []
		saved.loaded = true
		return
	var definition := POIConfig.definition_for_site(site)
	var building: Node3D
	for child in chunk.get_children():
		if child.get_meta("poi_id", "") == site.id: building = child
	if building == null: return
	var starter_site := definition.definition_id == &"starting_shelter"
	if starter_site: _spawn_starter_actors(building, container)
	var barrel_site: bool = definition.barrel_decoy
	if barrel_site: _spawn_barrel_decoy(building, container, site.id)
	var offroad: bool = site.get("placement", "roadside") == "off_road"
	var loot_domain := "offroad_loot" if offroad else ("minor_loot" if site.get("minor", false) else "walk_in_loot")
	if not definition.content_domain.is_empty(): loot_domain = definition.content_domain + "_loot"
	var rng: RandomNumberGenerator = _content_rng(generator, site, loot_domain)
	for point in building.find_children("*", "Marker3D", true, false):
		if starter_site: continue
		if not point is PoiLootPoint: continue
		_spawn_loot(point, rng, container, "outdoor:%s:%s" % [site.id, building.get_path_to(point)])
	if barrel_site and definition.enemy_count_range.y > 0 and not StartRun.quiet(generator.get_parent()):
		var domain := "offroad" if offroad else "minor"
		if not definition.content_domain.is_empty(): domain = definition.content_domain
		var enemies: RandomNumberGenerator = _content_rng(generator, site, domain + "_enemies")
		var species: RandomNumberGenerator = _content_rng(generator, site, domain + "_enemy_species")
		var points := building.get_node("EnemySpawns").get_children()
		var count := enemies.randi_range(definition.enemy_count_range.x, definition.enemy_count_range.y)
		for i in range(count):
			var selected := enemies.randi_range(0, points.size() - 1)
			var point: Marker3D = points.pop_at(selected)
			if species.randf() >= Difficulty.monster_chance(BarrelManSettings.MINOR_CHANCE): continue
			var monster: BarrelMan = load(RoadSpawns.BARREL_MAN_SCENE).instantiate()
			container.add_child(monster)
			monster.global_transform = point.global_transform
			monster.global_position = _ground_position(building, point.global_position, monster)
	generator.outdoor_sites[site.id] = {"definition_id": str(definition.definition_id), "content_version": definition.content_version, "loaded": true, "actors": []}

static func _spawn_loot(point: PoiLootPoint, rng: RandomNumberGenerator, container: Node3D, source_key: String) -> Item:
	var scene := point.roll_scene(rng)
	if scene == null: return null
	var substitute := point.loot_table == null and scene.resource_path == ScavengeLoot.LEGACY
	if substitute: scene = load(ScavengeLoot.scene_for(source_key))
	if scene.resource_path in ScavengeLoot.BULKY_SALVAGE:
		if not point.large_salvage_floor_offset.is_finite(): return null
		var cargo := scene.instantiate() as Item
		var pose := _salvage_floor_pose(point, cargo.get_placement_bounds())
		if pose.is_empty():
			cargo.free()
			return null
		container.add_child(cargo)
		cargo.apply_found_state(source_key)
		cargo.global_transform = pose.transform
		return cargo
	var item: Item = scene.instantiate()
	container.add_child(item)
	item.apply_found_state(source_key)
	item.global_transform = ScavengeLoot.marker_transform(item, point.global_transform) if substitute else point.global_transform
	return item

static func _salvage_floor_pose(point: PoiLootPoint, bounds: AABB) -> Dictionary:
	var floor := point.global_transform * point.large_salvage_floor_offset
	var space := point.get_world_3d().direct_space_state
	# Check all four corners against the authored floor height. A ledge or a
	# stack of clutter under only part of the footprint cannot hold this roll.
	var highest := -INF
	var lowest := INF
	for x: float in [bounds.position.x, bounds.end.x]:
		for z: float in [bounds.position.z, bounds.end.z]:
			var corner := floor + point.global_basis * Vector3(x * 0.96, 0, z * 0.96)
			var ray := PhysicsRayQueryParameters3D.create(corner + Vector3.UP * 0.14, corner - Vector3.UP * 0.14, 1)
			var hit := space.intersect_ray(ray)
			if hit.is_empty() or hit.normal.y < 0.9: return {}
			highest = maxf(highest, hit.position.y)
			lowest = minf(lowest, hit.position.y)
	if highest - lowest > 0.05: return {}
	floor.y = highest
	var pose := Transform3D(point.global_basis, floor + Vector3.UP * (0.02 - bounds.position.y))
	var box := BoxShape3D.new()
	box.size = bounds.size
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	query.transform = pose.translated_local(bounds.get_center())
	query.collision_mask = 1
	return {"transform": pose} if space.intersect_shape(query, 1).is_empty() else {}

## Content follows the site's stable identity. Authoring galleries pass a bare
## site dictionary without a plan; they use the same identity rule.
static func _content_rng(generator: Node, site: Dictionary, domain: String) -> RandomNumberGenerator:
	var version := SitePlan.LOOT_VERSION if domain.ends_with("_loot") else SitePlan.ENCOUNTER_VERSION
	if site.has("plan"): return site.plan.rng(domain, version)
	return SitePlan.random_for(generator.field.world_seed, str(site.id), domain, version)

static func _ground_position(building: Node3D, point: Vector3, actor: CollisionObject3D = null) -> Vector3:
	var query := PhysicsRayQueryParameters3D.create(point + Vector3.UP * 2.0, point - Vector3.UP * 4.0, 1)
	# The freshly added actor must never mistake its own top for the floor.
	if actor != null: query.exclude = [actor.get_rid()]
	var hit := building.get_world_3d().direct_space_state.intersect_ray(query)
	return hit.position if not hit.is_empty() else point

static func _spawn_barrel_decoy(building: Node3D, container: Node, site_id: String) -> void:
	var point := building.get_node_or_null("BarrelDecoy") as Marker3D
	if point == null:
		push_error("Barrel disguise site is missing its authored BarrelDecoy marker: " + str(building.scene_file_path))
		return
	var barrel: Item = load("res://props/oil_barrel.tscn").instantiate()
	barrel.restore_item_state({"id": "outdoor:%s:barrel_decoy" % site_id})
	container.add_child(barrel)
	barrel.global_transform = point.global_transform
	barrel.global_position = _ground_position(building, point.global_position, barrel) + Vector3.UP * 0.5

static func deactivate(generator: Node, site: Dictionary) -> void:
	if not generator.outdoor_sites.has(site.id): return
	var saved: Dictionary = generator.outdoor_sites[site.id]
	if not saved.loaded: return
	saved.actors = []
	# Spatial ownership includes items brought here and dropped by the player.
	# Mounted equipment/vehicle cargo remain owned by their vehicle.
	var container := WorldEntities.get_container(generator)
	var retiring: Array[Node] = []
	for actor in container.get_children() + generator.get_parent().get_children():
		if not actor is Node3D or not site.bounds.has_point(actor.global_position): continue
		var snapshot := WorldActorSnapshot.capture(actor)
		if snapshot.is_empty(): continue
		saved.actors.append(snapshot)
		retiring.append(actor)
	for actor in retiring:
		if actor is Item: actor.begin_world_transfer()
	for actor in retiring: actor.free()
	saved.loaded = false

static func validation_error(data: Dictionary) -> String:
	var sites: Variant = data.get("outdoor_sites", {})
	var keys: Variant = data.get("generated_keys", [])
	if not data.has_all(["outdoor_sites", "generated_keys"]): return "outdoor_sites.missing"
	if not sites is Dictionary: return "outdoor_sites"
	if not keys is Array: return "generated_keys"
	var seen := {}
	for key in keys:
		if not ChunkLayout.valid_key(key) or seen.has(key): return "generated_keys"
		seen[key] = true
	for id in sites:
		var entry: Variant = sites[id]
		if not id is String or not entry is Dictionary: return "outdoor_sites.id"
		if not entry.get("definition_id") is String: return "outdoor_sites.definition"
		var definition := POIConfig.definition(StringName(entry.get("definition_id", "")))
		if definition == null or definition.kind != PoiDefinition.Kind.WALK_IN: return "outdoor_sites.definition"
		if not entry.get("content_version") is int or entry.content_version != definition.content_version: return "outdoor_sites.content_version"
		if not entry.get("loaded") is bool or not entry.get("actors") is Array: return "outdoor_sites.actors"
		if entry.loaded and not entry.actors.is_empty(): return "outdoor_sites.loaded"
		for actor in entry.actors:
			var error := WorldActorSnapshot.validation_error(actor, "outdoor_sites.actor")
			if not error.is_empty(): return error
		var graph_error := WorldActorSnapshot.graph_error(entry.actors)
		if not graph_error.is_empty(): return "outdoor_sites." + graph_error
	return ""

static func _spawn_starter_actors(building: Node3D, container: Node) -> void:
	var scenes := {
		"StarterEquipment/CraftingStation": "res://equipment/crafting_station.tscn",
		"StarterEquipment/Scrapper": "res://equipment/scrapper.tscn",
		"StarterLoot/Flashlight": "res://props/flashlight.tscn",
		"StarterLoot/Pistol": PistolRules.PISTOL_SCENE,
		"StarterLoot/PistolAmmo1": PistolRules.AMMO_SCENE,
		"StarterLoot/PistolAmmo2": PistolRules.AMMO_SCENE,
		"StarterLoot/Battery": "res://props/battery.tscn",
		"StarterLoot/GasCan1": "res://props/gas_can.tscn",
		"StarterLoot/GasCan2": "res://props/gas_can.tscn",
		"StarterLoot/OilBarrel": "res://props/oil_barrel.tscn",
		"StarterLoot/Wheel": "res://props/wheel.tscn",
	}
	for i in range(1, 7): scenes["StarterLoot/Scrap%d" % i] = "res://props/scrap.tscn"
	for path in scenes:
		var point := building.get_node_or_null(NodePath(path)) as Marker3D
		if point == null:
			push_error("Starting shelter is missing marker: " + path)
			continue
		var actor: Node3D = load(scenes[path]).instantiate()
		container.add_child(actor)
		actor.global_transform = point.global_transform
		if actor is Item:
			actor.freeze = true
			actor.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
