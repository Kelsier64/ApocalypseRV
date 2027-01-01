extends RefCounted
## Generated world detail: the scatter catalog, solid scatter placement and
## knock-down road furniture on a built tile. Runs inside test_world_contracts.
## Feature plans and scatter ownership are covered by test_open_world.
const CONTRACTS = preload("res://tests/support/terrain_contracts.gd")
const WAIT = preload("res://tests/support/test_wait.gd")
const OPEN_SITES = preload("res://tests/support/open_sites.gd")

static func run(tree: SceneTree, world: Node3D, check: Callable) -> void:
	_check_catalog(check)
	var built := false
	for seed_value: int in CONTRACTS.SEEDS:
		if built: break
		built = await _check_tile(tree, world, WorldField.new(seed_value, CONTRACTS.profile()), check)
	check.call(built, "At least one sampled seed offers a tile with knock-down props to build")

static func _check_catalog(check: Callable) -> void:
	var ids := {}
	var meshes := true
	var bounded := true
	for layer in ScatterCatalog.layers():
		check.call(not ids.has(layer.id), "Scatter layer %s has a unique id (its RNG stream)" % layer.id)
		ids[layer.id] = true
		bounded = bounded and layer.spacing > 0.5 and not layer.variants.is_empty() and layer.scale_min <= layer.scale_max
		# A solid footprint keeps props off the shoulder that road encounters use.
		if layer.pattern == ScatterLayer.Pattern.CARRIAGEWAY: bounded = bounded and not layer.solid and layer.across.x >= 0.0 and layer.across.y < 1.5
		if layer.solid: bounded = bounded and layer.radius > 0.0 and layer.road_min >= 4.5 and layer.pattern == ScatterLayer.Pattern.GRID
		for variant in layer.variants:
			var mesh := ScatterMeshes.mesh(variant)
			meshes = meshes and mesh != null and mesh.get_surface_count() > 0 and mesh.get_faces().size() >= 3
			if layer.solid: meshes = meshes and ScatterMeshes.solid(variant).size.x > 0.05 and ScatterMeshes.solid(variant).size.y > 0.05
	check.call(ids.size() >= 12, "The catalog carries the natural, verge and carriageway layers")
	check.call(bounded, "Every scatter layer has variants and a legal footprint")
	var grown := {}
	for biome in BiomeCatalog.biomes():
		for layer: StringName in biome.scatter:
			check.call(ids.has(layer), "Biome %s weights an existing scatter layer %s" % [biome.id, layer])
			grown[layer] = true
	for layer in ScatterCatalog.layers():
		if layer.pattern == ScatterLayer.Pattern.GRID and layer.bank_min <= 0.0:
			check.call(grown.has(layer.id), "Some biome grows scatter layer %s" % layer.id)
	check.call(meshes, "Every scatter variant resolves to real geometry, and solids to a collision box")
	for id: StringName in ScatterMeshes.POSTS:
		var mesh := ScatterMeshes.mesh(id)
		check.call(mesh != null and mesh.get_faces().size() >= 12, "Knock-down prop %s has a mesh behind its post collider" % id)

static func _check_tile(tree: SceneTree, world: Node3D, field: WorldField, check: Callable) -> bool:
	# Road furniture stands beside trunk and county roads near the opening.
	var key := Vector2i(999999, 999999)
	for candidate: Vector2i in OPEN_SITES.spiral(6):
		var rect := field.tiles.rect(candidate, field.profile)
		if field.locations.roads_in(rect).any(func(road: OpenRoad) -> bool: return road.kind != OpenRoad.Kind.DIRT):
			var chunk := ChunkGenerator.new()
			chunk.set_meta("skip_actors", true)
			chunk.key = candidate
			world.add_child(chunk)
			await chunk.generate(field, POISpawner.new(), false)
			var found := chunk.get_children().any(func(child: Node) -> bool: return child is BreakableProps)
			chunk.free()
			if found:
				key = candidate
				break
	if key.x == 999999: return false
	var label := "seed %d tile %s: " % [field.world_seed, key]
	var chunk := ChunkGenerator.new()
	chunk.set_meta("skip_actors", true)
	chunk.key = key
	world.add_child(chunk)
	await chunk.generate(field, POISpawner.new(), false)
	var planned: Dictionary = ChunkGenerator.plan(WorldField.new(field.world_seed, CONTRACTS.profile()), key).scatter
	check.call(planned == ChunkGenerator.plan(field, key).scatter, label + "scatter placements match between the live field and a fresh one")
	_check_scatter_independence(field, key, planned, label, check)
	var solids := 0
	var legal := true
	var placements := 0
	var rect := field.tiles.rect(key, field.profile)
	for layer in ScatterCatalog.layers():
		for placement: Dictionary in planned.get(layer.id, []):
			placements += 1
			var pose: Transform3D = placement.pose
			legal = legal and int(placement.variant) >= 0 and int(placement.variant) < layer.variants.size() and pose.origin.is_finite()
			legal = legal and rect.grow(0.001).has_point(Vector2(pose.origin.x, pose.origin.z))
			if not layer.solid: continue
			solids += 1
			var sample := field.surface(pose.origin.x, pose.origin.z)
			legal = legal and not sample.reserved and not is_finite(float(sample.water_height))
			legal = legal and float(sample.road.distance) - float(sample.road.width) * 0.5 >= layer.road_min - 0.5
			for site: Dictionary in field.sites_near(pose.origin, 8.0): legal = legal and field.court_distance(pose.origin.x, pose.origin.z, site) >= 8.0
	check.call(placements > 0 and legal, label + "scatter stays on its tile; solids avoid water, courts and the shoulder (%d placements)" % placements)
	var body := chunk.get_node_or_null("ScatterSolids") as StaticBody3D
	check.call(solids == 0 or (body != null and body.get_child_count() == solids and body.collision_layer == 1), label + "every solid placement has one collider on the world layer (%d)" % solids)
	var props: Array[BreakableProps] = []
	for child in chunk.get_children():
		if child is BreakableProps: props.append(child)
	check.call(props.size() >= 1, label + "road furniture is a knock-down body")
	var built := false
	for prop in props:
		check.call(prop.collision_layer == TreeImpact.SHRUB_LAYER and prop.collision_mask == 0 and prop.get_child_count() > 0, label + "%s collides with the RV only" % prop.name)
		check.call(TreeImpact.retained_for(prop) > TreeImpact.SPEED_RETAINED and TreeImpact.retained_for(chunk.get_node("ForestTrunks")) == TreeImpact.SPEED_RETAINED, label + "%s costs the RV less speed than a tree trunk" % prop.name)
		if built: continue
		built = true
		var struck := prop.get_child(0) as CollisionShape3D
		var ledger_key: String = struck.get_meta("tree_id")
		var count := prop.get_child_count()
		check.call(prop.vehicle_tree_impact(0, Vector3.FORWARD * 8.0) and not prop.vehicle_tree_impact(0, Vector3.FORWARD * 8.0), label + "a prop yields to exactly one impact")
		await tree.process_frame
		check.call(struck.disabled and prop.vehicle_tree_is_broken(0) and field.destroyed_trees.has(ledger_key) and TreeImpact.valid_ledger(field.destroyed_trees), label + "the knocked prop is tombstoned in the saved ledger")
		var title := str(prop.name)
		var items: Array[Dictionary] = []
		for shape: CollisionShape3D in prop.get_children():
			var visual: Dictionary = prop.visuals[shape.get_meta("tree_point")]
			check.call(visual.node is MultiMeshInstance3D, label + "each knock-down collider maps to one batched instance")
			items.append({"mesh": &"marker_0", "pose": Transform3D(Basis.IDENTITY, shape.get_meta("tree_point"))})
		var rebuilt := BreakableProps.build(chunk, title + "Rebuilt", items)
		check.call(rebuilt != null and rebuilt.get_child_count() == count - 1, label + "rebuilding the tile omits the tombstoned prop")
	if not await WAIT.navigation_ready(tree, [chunk]): check.call(false, label + "navigation publishes with detail colliders present")
	chunk.queue_free()
	await tree.process_frame
	field.destroyed_trees.clear()
	return true

## A-19: a candidate an earlier layer blocked must consume the same layer
## stream as one it accepts, so later candidates keep their samples.
static func _check_scatter_independence(field: WorldField, key: Vector2i, planned: Dictionary, label: String, check: Callable) -> void:
	var grid: TerrainGrid = ChunkGenerator.plan(field, key).grid
	var rect := field.tiles.rect(key, field.profile)
	var exercised := false
	var aligned := true
	for layer in ScatterCatalog.layers():
		if layer.radius <= 0.0 or planned.get(layer.id, []).is_empty(): continue
		var point: Vector3 = planned[layer.id][0].pose.origin
		for trial in 64:
			var free := RandomNumberGenerator.new()
			free.seed = hash([key, layer.id, trial])
			var blocked := RandomNumberGenerator.new()
			blocked.seed = free.seed
			var claimed := {}
			ScatterScenery._claim(claimed, point.x, point.z, 40.0)
			var accepted: Array[Dictionary] = []
			var rejected: Array[Dictionary] = []
			ScatterScenery._consider(field, layer, free, {}, grid, point.x, point.z, accepted, rect)
			ScatterScenery._consider(field, layer, blocked, claimed, grid, point.x, point.z, rejected, rect)
			aligned = aligned and free.state == blocked.state and rejected.is_empty()
			exercised = exercised or not accepted.is_empty()
	check.call(exercised and aligned, label + "a scatter candidate blocked by an earlier claim consumes the same layer stream as an accepted one")

