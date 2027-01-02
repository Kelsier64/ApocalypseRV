extends Node3D
class_name ChunkGenerator
## One square tile of the open world. Construct only the layers already planned.
const TERRAIN_V14 = preload("res://world/terrain/terrain_v14.gdshader")
const SLICE_BUDGET_USEC := 4000
var field: WorldField
var layout := ChunkLayout.new()
var key := Vector2i.ZERO
var timing := {}
var sites: Array[Dictionary] = []
var decoration_positions: Array[Vector3] = []
var pending_walk_ins: Array[Dictionary] = []
var walk_in_support_keys: Dictionary = {}
var build_ms: float = 0.0
var worker_build_ms: float = 0.0
var max_slice_ms: float = 0.0
var _slice_start: int
var navigation: NavigationRegion3D
var navigation_ready := false
var giant_navigation: NavigationRegion3D
var giant_navigation_ready := true
## The giant's ground without tree trunks, baked only while a giant is near.
var charge_navigation: NavigationRegion3D
## True while a bake thread still owns a charge mesh; the tile must stay.
var charge_navigation_baking := false
var _charge_wanted := false
var _charge_bake: NavigationRegion3D
## The full navigation build that the charge region was baked from.
var _charge_source: NavigationMeshSourceGeometryData3D
var actors_deferred := false
var _regular_navigation_ready := false
var _terrain: MeshInstance3D
var road_spawns: Dictionary = {}
var _sliced := false
var _goods: Array[Dictionary] = [] ## Supplies of a station that still have to be laid out.
var _stocked: Array[StationFloors] = []
var grid: TerrainGrid
var _road_monsters_spawned := false
var _navigation_dirty := false
var _navigation_rebuild_timer: Timer
var _navigation_publications: Array[Dictionary] = []
var _navigation_source: NavigationMeshSourceGeometryData3D
var _navigation_indices: PackedInt32Array
var _tree_index_starts: Dictionary[String, int] = {}
var _removed_tree_indices: Array[int] = []
var _pending_tree_ids: Dictionary[String, bool] = {}
var _full_navigation_rebuild := false
const TREE_INDEX_COUNT := 36
## Detail height error that adds no samples between contour vertices.
const CONTOUR_ONLY_ERROR := 64.0
var has_crossing := false
var _decks: Array[Dictionary] = []
var _neighbour_sites: Array[Dictionary] = []
var _deep_spans: Array[AABB] = []

func _enter_tree() -> void:
	if not _navigation_publications.is_empty() and not get_tree().process_frame.is_connected(_poll_navigation_publications):
		get_tree().process_frame.connect(_poll_navigation_publications)

func _exit_tree() -> void:
	if get_tree().process_frame.is_connected(_poll_navigation_publications):
		get_tree().process_frame.disconnect(_poll_navigation_publications)

func generate(data: WorldField, spawner: POISpawner, gradual := false) -> void:
	_slice_start = Time.get_ticks_usec()
	_sliced = gradual
	field = data
	var world := data
	name = "Tile_%d_%d" % [key.x, key.y]
	var planned: Dictionary
	if gradual:
		# A worker owns its surface/region caches. Share only immutable site and tree plans.
		var sampler := WorldField.new(world.world_seed, world.profile)
		sampler.locations.reuse(world.locations)
		for neighbour in layout.neighbours(key):
			if world.forest_cache.has(neighbour): sampler.remember_trees(neighbour, world.forest_cache[neighbour])
		planned = await _await_worker(_start_worker(get_tree(), plan.bind(sampler, key), "Open terrain"))
		world.locations.reuse(sampler.locations)
		for cell: Vector2i in sampler.forest_cache: world.remember_trees(cell, sampler.forest_cache[cell])
	else:
		planned = plan(world, key)
	sites = planned.sites
	_neighbour_sites = planned.neighbours
	# Hold loaded PackedScenes through construction so the spawner's and the
	# navigation bake's normal ResourceLoader lookups reuse them instead of
	# reading a cold scene inside one slice.
	var held := {}
	if gradual: _request_scenes(held, planned)
	await _build_ground(gradual, planned)
	_deep_spans = planned.deep
	if not planned.water.is_empty():
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, planned.water)
		var node := _mesh(mesh, "RiverWater", false)
		var material := ShaderMaterial.new()
		material.shader = OpenCrossings.WATER
		node.material_override = material
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	has_crossing = planned.has_crossing
	_decks = planned.decks
	for deck in _decks:
		if deck.owned: OpenCrossings.build(self, deck.road, deck.span)
	road_spawns = planned.roadside.events
	for result: Dictionary in held.values():
		while result.is_empty(): await _pause()
	RoadSpawns.build_static(self, road_spawns)
	OpenRoadside.build(self, planned.roadside)
	var shelters := {}
	for site in sites:
		var sliced: bool = gradual and site.plan.definition.exterior == PoiDefinition.Exterior.RELAY
		var building := _build_site(site, spawner, not sliced)
		if building is ModularMegashelter:
			shelters[site.id] = building
		if sliced and building != null:
			var job := _start_worker(get_tree(), ModularMegashelter.visuals_job(site.exterior_plan), "Relay facade")
			await building.build_visuals_gradual(self, job)
		if building is ModularMegashelter and building.floors != null: _stocked.append(building.floors)
		if gradual and slice_exhausted(): await _pause()
	for apron: Dictionary in planned.aprons:
		var paving := RelayApron.build(apron.grounds, apron.slabs, not apron.abandoned)
		add_child(paving)
		var shelter: ModularMegashelter = shelters.get(apron.grounds.site.id)
		if shelter != null: shelter.attach_apron(paving)
		if gradual and slice_exhausted(): await _pause()
	FeatureBuilder.build_tile(self, planned.features)
	RelayRemains.build(self, planned.remains)
	await RelayFront.build(self, planned.remains.front, gradual)
	if gradual and slice_exhausted(): await _pause()
	await ForestScenery.build_trees(self, world.trees(key, grid), gradual)
	await ForestScenery.build_brush(self, planned.brush, gradual)
	await ScatterScenery.build_placements(self, planned.scatter, gradual)
	await TallGrass.build(self, planned.grass, gradual)
	if gradual: await _pause()
	await _build_navigation(gradual)
	_stabilize_support_names(self)
	ForestFog.build(self)
	held.clear()
	_measure_slice()

## Starts loader-thread loads for every scene this tile instantiates: its own
## sites, neighbouring sites whose collision the navigation bake reads, and
## road wrecks. Each result fills once its load finishes.
func _request_scenes(held: Dictionary, planned: Dictionary) -> void:
	var paths: Array[String] = []
	for site: Dictionary in planned.sites + planned.neighbours:
		var definition := POIConfig.definition_for_site(site)
		if definition != null: paths.append(definition.scene_path)
	for placement: Dictionary in planned.roadside.events.wrecks: paths.append(placement.scene)
	for path in paths:
		if held.has(path): continue
		var result := {}
		held[path] = result
		_load_site_scene(path, get_tree(), result)

static func plan(world: WorldField, cell: Vector2i) -> Dictionary:
	var bounds := world.tiles.rect(cell, world.profile)
	# Resolve the exterior once on the planning worker, including across
	# navigation seams. Scene instantiation still belongs to the main thread.
	var owned: Array[Dictionary] = []
	var neighbours: Array[Dictionary] = []
	for site in world.sites_at_tile(cell):
		var home := world.tiles.at(site.building.origin, world.profile) == cell
		if not home and cell not in world.tiles.covering(site.bounds.grow(5.0), world.profile): continue
		if site.plan.definition.exterior == PoiDefinition.Exterior.RELAY:
			site.exterior_plan = world.grounds(site.plan).plan
			StationLayout.of(site.exterior_plan) # Worked out here, off the main thread.
		if home: owned.append(site)
		else: neighbours.append(site)
	var result := _sample_ground(world, bounds, owned)
	result.neighbours = neighbours
	result.features = world.details(cell)
	var brush: Array[Transform3D] = []
	result.remains = RelayRemains.plan_tile(world, cell, result.grid)
	result.scatter = ScatterScenery.plan_tile(world, cell, result.grid, brush, result.remains.claims)
	result.brush = brush
	result.grass = world.grass.plan(world, cell, result.grid)
	result.aprons = []
	for site in owned:
		if site.plan.definition.exterior != PoiDefinition.Exterior.RELAY: continue
		var abandoned := world.relay_abandoned(site.id)
		result.aprons.append({"grounds": world.grounds(site.plan), "abandoned": abandoned,
			"slabs": RelayApron.prepare(world.grounds(site.plan), abandoned)})
	for neighbour in world.tiles.neighbours(cell): world.trees(neighbour)
	var spans: Array[AABB] = []
	result.water = _water(result.grid, spans)
	result.deep = spans
	result.has_crossing = false
	var decks: Array[Dictionary] = []
	var near := bounds.grow(12.0)
	for road in world.locations.roads_in(near):
		for span in road.crossings:
			var center := road.frame((span.first + span.last) >> 1).origin
			for i in range(span.first, span.last+1):
				if not near.has_point(road.points[i]): continue
				result.has_crossing = true
				if span.kind >= OpenRoad.Crossing.CULVERT:
					decks.append({"road": road, "span": span, "owned": world.tiles.at(center, world.profile) == cell})
				break
	result.decks = decks
	result.roadside = OpenRoadside.plan(world, cell, result.grid, result)
	result.roadside.events.wrecks.append_array(result.remains.wrecks)
	result.roadside.events.loot.append_array(result.remains.loot)
	return result

static func _load_site_scene(path: String, tree: SceneTree, result: Dictionary) -> void:
	# Godot 4.7's dummy renderer cannot allocate mesh RIDs concurrently with
	# chunk construction (godotengine/godot#121949).
	if DisplayServer.get_name() == "headless":
		result.scene = ResourceLoader.load(path, "PackedScene") as PackedScene
		return
	# Drain the load even if a world transition frees the requesting tile.
	var scene: PackedScene
	if ResourceLoader.load_threaded_request(path, "PackedScene") == OK:
		while ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			await tree.process_frame
		scene = ResourceLoader.load_threaded_get(path) as PackedScene
	result.scene = scene

func _measure_slice() -> void:
	var elapsed := (Time.get_ticks_usec() - _slice_start) / 1000.0
	build_ms += elapsed
	max_slice_ms = maxf(max_slice_ms, elapsed)
	if elapsed > 12.0 and "--profile-streaming" in OS.get_cmdline_user_args():
		print("STREAM_SLICE ms=%.2f stack=%s" % [elapsed, get_stack()])

func _pause() -> void:
	_measure_slice()
	await get_tree().process_frame
	_slice_start = Time.get_ticks_usec()

func slice_exhausted() -> bool:
	return Time.get_ticks_usec() - _slice_start >= SLICE_BUDGET_USEC

func _await_worker(result: Dictionary) -> Variant:
	while not result.done: await _pause()
	worker_build_ms += result.ms
	return result.value

static func _start_worker(tree: SceneTree, work: Callable, label: String) -> Dictionary:
	var output := [null, 0.0]
	var result := {"done": false, "value": null}
	var compute := func() -> void:
		var start := Time.get_ticks_usec()
		output[0] = work.call()
		output[1] = (Time.get_ticks_usec() - start) / 1000.0
	var task := WorkerThreadPool.add_task(compute, true, label)
	var join := func() -> void:
		WorkerThreadPool.wait_for_task_completion(task)
		result.value = output[0]
		result.ms = output[1]
		result.done = true
	# Scene changes can discard the chunk while work is outstanding. The root
	# outlives those changes and joins the task if shutdown ends frame polling.
	tree.root.tree_exiting.connect(join, CONNECT_ONE_SHOT)
	_finish_worker(tree, task, join)
	return result

static func _finish_worker(tree: SceneTree, task: int, join: Callable) -> void:
	while not WorkerThreadPool.is_task_completed(task): await tree.process_frame
	tree.root.tree_exiting.disconnect(join)
	join.call()

static func _sample_ground(field: WorldField, bounds: Rect2, sites: Array[Dictionary]) -> Dictionary:
	var step := field.profile.terrain_step
	var nx := roundi(bounds.size.x / step)
	var step_x := bounds.size.x / nx
	var nz := roundi(bounds.size.y / step)
	var z0 := bounds.end.y
	var rows: Array = []
	for j in range(-1, nz + 2):
		var row: Array = []
		for i in range(-1, nx + 2):
			row.append(field.surface(bounds.position.x + i * step_x, z0 - j * step))
		rows.append(row)
	var grid := TerrainGrid.from_samples(rows, bounds.position.x - step_x, z0 + step, step_x, step, true)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT)
	st.set_custom_format(1, SurfaceTool.CUSTOM_RGBA_FLOAT)
	st.set_custom_format(2, SurfaceTool.CUSTOM_RGBA8_UNORM)
	for j in range(nz + 1):
		for i in range(nx + 1):
			var sample: Dictionary = rows[j + 1][i + 1]
			var normal := Vector3((float(rows[j + 1][i].height) - float(rows[j + 1][i + 2].height)) * step / step_x, 2.0 * step, float(rows[j + 2][i + 1].height) - float(rows[j][i + 1].height)).normalized()
			var color := Color("454e43").lerp(Color("716b54"), float(sample.river_bank) * 0.72)
			var point := Vector2(bounds.position.x + i * step_x, z0 - j * step)
			var channels := Color(0, 0, 0, 0)
			if not is_finite(float(sample.water_height)):
				var ground := field.soil_at(point, sample.biome)
				channels = ground.channels()
				color = field.ground_tint(point, sample, Vector2(normal.x, normal.z).length() / normal.y, ground)
			# Alpha carries the surviving trail trace to the terrain shader (1 = full).
			color.a = float(sample.track)
			st.set_normal(normal)
			st.set_color(color)
			st.set_custom(0, sample.road.get("edges", Color(12, 12, 12, 0)))
			st.set_custom(1, field.track_data(point, sample))
			st.set_custom(2, channels)
			st.set_uv(Vector2(sample.gravel, sample.river_bank))
			st.set_uv2(field.surface_weights(sample))
			st.add_vertex(Vector3(bounds.position.x + i * step_x, sample.height, z0 - j * step))
	preload("res://world/terrain/open_tracks.gd").refine(field, rows, grid, st)
	if grid.refined: return {"sites": sites, "grid": grid, "arrays": st.commit_to_arrays()}
	for j in range(nz):
		for i in range(nx):
			var a := j * (nx + 1) + i
			var b := a + nx + 1
			for v in [a, b, b+1, a, b+1, a+1]: st.add_index(v)
	return {"sites": sites, "grid": grid, "arrays": st.commit_to_arrays()}

func _build_ground(gradual: bool, ground: Dictionary) -> void:
	grid = ground.grid
	var mesh := ArrayMesh.new()
	var flags := (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		| Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT
		| Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM2_SHIFT)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, ground.arrays, [], {}, flags)
	if gradual and slice_exhausted(): await _pause()
	_terrain = _mesh(mesh, "Ground", false)
	_build_height_collision()
	timing.collision = Time.get_ticks_usec()
	var mat := ShaderMaterial.new()
	mat.shader = TERRAIN_V14
	mat.set_shader_parameter("open_roads", true)
	mat.set_shader_parameter("ground_texture", preload("res://assets/materials/industrial/forest_floor.png"))
	_terrain.material_override = mat
	if gradual: await _pause()

func _build_height_collision() -> void:
	# Use the sampled lattice directly. Trimesh ray tests can miss a shared
	# vertex even in a fully loaded tile. Skip the one-sample normal halo.
	var heights := PackedFloat32Array()
	var lattice := grid.refined if grid.refined else grid
	var halo := 2 if grid.refined else 1
	for j in range(lattice.rows - halo - 1, halo - 1, -1):
		heights.append_array(lattice.heights.slice(j * lattice.columns + halo, (j + 1) * lattice.columns - halo))
	var shape := HeightMapShape3D.new()
	shape.map_width = lattice.columns - 2 * halo
	shape.map_depth = lattice.rows - 2 * halo
	# The engine stores 64-bit heights in double-precision builds. An Array converts to either.
	shape.map_data = Array(heights)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	var center := layout.rect(key, field.profile).get_center()
	collider.position = Vector3(center.x, 0, center.y)
	collider.scale = Vector3(lattice.step_x, 1, lattice.step_z)
	var body := StaticBody3D.new()
	body.add_child(collider)
	_terrain.add_child(body)

func _mesh(mesh: ArrayMesh, title: String, collision: bool) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = title
	node.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.98
	node.material_override = mat
	add_child(node)
	if collision:
		var body := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		shape.shape = mesh.create_trimesh_shape()
		body.add_child(shape)
		node.add_child(body)
	return node

func _build_site(site: Dictionary, spawner: POISpawner, include_visuals: bool = true) -> Node3D:
	var exterior: Node3D
	if site.kind in ["entrance", "walk_in"]:
		exterior = spawner.spawn_site(site, self, include_visuals)
		if include_visuals and exterior is BunkerEntrance: exterior.dress_ground(field)
		if exterior != null and site.kind == "walk_in":
			pending_walk_ins.append(site)
			var required := WalkInSites.salvage_support_keys(exterior, layout, field.profile)
			required.erase(key)
			if not required.is_empty(): walk_in_support_keys[site.id] = required
	return exterior

func request_navigation_rebuild(tree_id: String = "") -> void:
	if tree_id.is_empty(): _full_navigation_rebuild = true
	else: _pending_tree_ids[tree_id] = true
	_schedule_navigation_rebuild()

func _schedule_navigation_rebuild() -> void:
	_navigation_dirty = true
	if _navigation_rebuild_timer == null:
		_navigation_rebuild_timer = Timer.new()
		_navigation_rebuild_timer.one_shot = true
		_navigation_rebuild_timer.timeout.connect(_rebuild_navigation)
		add_child(_navigation_rebuild_timer)
	_navigation_rebuild_timer.start(0.35)

func _rebuild_navigation() -> void:
	if not navigation_ready: return # The current bake will schedule pending edits.
	_navigation_dirty = false
	if _full_navigation_rebuild:
		_full_navigation_rebuild = false
		_pending_tree_ids.clear()
		_build_navigation()
		return
	var previous_count := _removed_tree_indices.size()
	for tree_id in _pending_tree_ids:
		if _tree_index_starts.has(tree_id):
			_removed_tree_indices.append(_tree_index_starts[tree_id])
			_tree_index_starts.erase(tree_id)
	_pending_tree_ids.clear()
	if _removed_tree_indices.size() == previous_count: return
	_removed_tree_indices.sort()
	var indices := PackedInt32Array()
	var start := 0
	for removed in _removed_tree_indices:
		indices.append_array(_navigation_indices.slice(start, removed))
		start = removed + TREE_INDEX_COUNT
	indices.append_array(_navigation_indices.slice(start))
	# Keep the original vertical bake extent and the order of all remaining
	# triangles. Recast never rasterizes the unreferenced trunk vertices.
	_navigation_source.set_indices(indices)
	_bake_navigation(navigation.navigation_mesh.duplicate(), giant_navigation.navigation_mesh.duplicate(), _navigation_source)

func _parse_trunks(_nav: NavigationMesh, source: NavigationMeshSourceGeometryData3D, node: Node, trunks: ForestTrunks, box: Array) -> void:
	if node != trunks: return
	var offset := source.get_indices().size()
	for owner_id: int in trunks.get_shape_owners():
		if trunks.is_shape_owner_disabled(owner_id): continue
		var shape := trunks.shape_owner_get_owner(owner_id) as CollisionShape3D
		_tree_index_starts[shape.get_meta("tree_id")] = offset
		source.add_mesh_array(box, trunks.global_transform * trunks.shape_owner_get_transform(owner_id))
		offset += TREE_INDEX_COUNT

func _build_navigation(gradual: bool = false) -> void:
	navigation_ready = false
	_regular_navigation_ready = false
	giant_navigation_ready = false
	var neighbours := layout.neighbours(key)
	var nav := NavigationMesh.new()
	nav.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nav.geometry_collision_mask &= ~(TreeImpact.SHRUB_LAYER | RelayRemains.LAYER)
	nav.agent_height = 2.0
	nav.agent_radius = 0.5
	nav.agent_max_climb = 0.25
	nav.agent_max_slope = 40.0
	nav.cell_size = 0.25
	nav.cell_height = 0.25
	# Sub-metre ground noise should not introduce near-collinear detail
	# triangles into the already walkable voxel contour.
	nav.detail_sample_max_error = CONTOUR_ONLY_ERROR
	# Follow the road profile instead of interpolating from distant banks.
	# Allow two extra voxels on dirt to avoid near-coincident detail edges.
	if has_crossing: nav.detail_sample_max_error = 2.0
	elif grid.refined: nav.detail_sample_max_error = 4.0
	nav.border_size = 1.0
	var bounds := layout.rect(key, field.profile)
	if navigation == null:
		navigation = NavigationRegion3D.new()
		navigation.name = "ChunkNavigationRegion"
		# Exact grid-aligned seam edges merge through the map's edge hash.
		# Margin matching otherwise compares every forest-hole edge pair.
		navigation.use_edge_connections = false
		# Keep the mutable background bake detached from the live region. Its
		# changed signal must not race the immutable publication in the callback.
		navigation.navigation_mesh = nav.duplicate()
		add_child(navigation)
	var source := NavigationMeshSourceGeometryData3D.new()
	_tree_index_starts.clear()
	_removed_tree_indices.clear()
	# Moving leaves block physics, but their doorways remain in the static bake.
	var gate_layers: Dictionary = {}
	var floors: StationFloors
	# Closed bridge undersides remain physical, but navigation uses the exact
	# asphalt top once instead of rasterizing two surfaces 15cm apart.
	for body: CollisionObject3D in find_children("*", "CollisionObject3D", true, false):
		if body.get_meta("bridge_deck", false):
			gate_layers[body] = body.collision_layer
			body.collision_layer = 0
	for building in get_children():
		if building.get_meta("poi_definition_id", "") == &"starting_shelter":
			for leaf_name in ["GarageGate/LeftLeaf", "GarageGate/RightLeaf"]:
				var leaf := building.get_node_or_null(NodePath(leaf_name)) as CollisionObject3D
				if leaf != null:
					gate_layers[leaf] = leaf.collision_layer
					leaf.collision_layer = 0
		elif building is ModularMegashelter and building.floors != null:
			floors = building.floors # Parsed room by room below.
			for body: CollisionObject3D in floors.find_children("*", "CollisionObject3D", true, false):
				gate_layers[body] = body.collision_layer
				body.collision_layer = 0
	var trunks := get_node_or_null("ForestTrunks") as ForestTrunks
	if trunks == null:
		NavigationServer3D.parse_source_geometry_data(nav, source, self)
	else:
		# Emit the same box arrays at the same point in the traversal as the
		# engine's static-body parser, with an index span for each tree ID.
		var box := BoxMesh.new()
		box.size = Vector3.ONE
		var parser := NavigationServer3D.source_geometry_parser_create()
		NavigationServer3D.source_geometry_parser_set_callback(parser, _parse_trunks.bind(trunks, box.get_mesh_arrays()))
		var trunk_layer := trunks.collision_layer
		trunks.collision_layer = 0
		NavigationServer3D.parse_source_geometry_data(nav, source, self)
		trunks.collision_layer = trunk_layer
		NavigationServer3D.source_geometry_parser_set_callback(parser, Callable())
		NavigationServer3D.free_rid(parser)
	_append_water_obstacles(source)
	_append_wrecks(source)
	# Closed mesh shells alone can leave terrain navigation underneath them.
	# Authored solid decorative volumes explicitly remove that interior space.
	for building in get_children():
		if not building.get_meta("navigation_solid_geometry", false) and building.get_meta("poi_definition_id", "") != &"starting_shelter": continue
		for shape in building.find_children("*", "CollisionShape3D", true, false):
			if shape.get_meta("navigation_solid", false) and not shape.disabled:
				_append_solid_obstruction(source, shape.shape, global_transform.affine_inverse() * shape.global_transform, shape.get_meta("navigation_margins", SOLID_MARGINS))
	for leaf in gate_layers: leaf.collision_layer = gate_layers[leaf]
	if gradual: await _pause()
	if floors != null: await _append_rooms(nav, source, floors, gradual)
	await _append_halo(source, bounds, gradual)
	_append_neighbour_obstacles(source, nav.geometry_collision_mask)
	var near := bounds.grow(5.0)
	for neighbour in neighbours:
		var planned := _seam_trees(neighbour)
		for i in range(planned.size()):
			var tree_id := TreeImpact.forest_id(neighbour, i)
			if field.destroyed_trees.has(tree_id): continue
			var tree: Dictionary = planned[i]
			if not near.has_point(Vector2(tree.point.x, tree.point.z)): continue
			_tree_index_starts[tree_id] = source.get_indices().size()
			_append_box_faces(source, Vector3.ONE, tree.trunk)
	# Mountain roads can rise above the old fixed 150m ceiling. Derive only
	# the vertical bake extent from the complete collision/halo/obstacle source.
	# Shared voxel-aligned heights keep neighbouring tiles on the same lattice.
	var source_bounds := source.get_bounds()
	var vertical_padding := maxf(nav.agent_height, SlenderSpeakerSpawns.HEIGHT) + nav.agent_max_climb + nav.cell_height * 2.0
	var bottom := floorf((source_bounds.position.y - vertical_padding) / nav.cell_height) * nav.cell_height
	var top := ceilf((source_bounds.end.y + vertical_padding) / nav.cell_height) * nav.cell_height
	nav.filter_baking_aabb = _bake_bounds(bounds, nav, bottom, top)
	var giant_nav: NavigationMesh = nav.duplicate()
	giant_nav.agent_height = SlenderSpeakerSpawns.HEIGHT
	giant_nav.agent_radius = SlenderSpeakerSpawns.RADIUS
	# Four voxels represent the requested 1.1m radius exactly; 0.5m cells
	# silently round it up to 1.5m and reject otherwise legal forest gaps.
	# At this voxel width, fine dirt detail can create three triangles
	# on one edge. Allow half a voxel more vertical error away from crossings.
	if grid.refined and not has_crossing: giant_nav.detail_sample_max_error = 4.5
	giant_nav.cell_size = 0.275
	giant_nav.border_size = 2.2
	giant_nav.filter_baking_aabb = _bake_bounds(bounds, giant_nav, bottom, top)
	if giant_navigation == null:
		giant_navigation = NavigationRegion3D.new()
		giant_navigation.name = "GiantNavigationRegion"
		giant_navigation.use_edge_connections = false
		giant_navigation.navigation_mesh = giant_nav.duplicate()
		add_child(giant_navigation)
	giant_navigation.set_navigation_map(get_parent().giant_navigation_map)
	_navigation_source = source
	_navigation_indices = source.get_indices()
	_bake_navigation(nav, giant_nav, source)

func _append_rooms(nav: NavigationMesh, source: NavigationMeshSourceGeometryData3D, floors: StationFloors, gradual: bool) -> void:
	nav.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_GROUPS_WITH_CHILDREN
	nav.geometry_source_group_name = &"navigation_room_%d" % get_instance_id()
	for room in floors.get_children():
		if not room is PoiRoom: continue
		if gradual and slice_exhausted(): await _pause()
		# The doors move, so the way through them stays in the bake.
		var leaves := room.find_children("Leaf", "CollisionObject3D", true, false)
		var layers := leaves.map(func(leaf: CollisionObject3D) -> int: return leaf.collision_layer)
		for leaf: CollisionObject3D in leaves: leaf.collision_layer = 0
		var part := NavigationMeshSourceGeometryData3D.new()
		room.add_to_group(nav.geometry_source_group_name)
		NavigationServer3D.parse_source_geometry_data(nav, part, self)
		room.remove_from_group(nav.geometry_source_group_name)
		for index in leaves.size(): leaves[index].collision_layer = layers[index]
		source.merge(part)
	nav.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_ROOT_NODE_CHILDREN
	nav.geometry_source_group_name = NavigationMesh.new().geometry_source_group_name

## Wrecks can move, so the engine's static-body parser passes over them.
func _append_wrecks(source: NavigationMeshSourceGeometryData3D) -> void:
	for child in get_children():
		if not child is RoadWreck or child.is_queued_for_deletion(): continue
		for shape: CollisionShape3D in child.find_children("*", "CollisionShape3D", false, false):
			if shape.shape is BoxShape3D: _append_box_faces(source, shape.shape.size, global_transform.affine_inverse() * shape.global_transform)

func _seam_trees(neighbour: Vector2i) -> Array[Dictionary]:
	return field.trees(neighbour)

func _append_water_obstacles(source: NavigationMeshSourceGeometryData3D) -> void:
	for deck in _decks: OpenCrossings.add_navigation(source, deck.road, deck.span)
	for span in _deep_spans:
		var a := span.position
		var b := span.end
		var outline := PackedVector3Array([Vector3(a.x, 0, a.z), Vector3(b.x, 0, a.z), Vector3(b.x, 0, b.z), Vector3(a.x, 0, b.z)])
		source.add_projected_obstruction(outline, a.y, span.size.y, false)
	for pond: Dictionary in field.details(key).get("ponds", []):
		source.add_projected_obstruction(WorldFeatures.pond_outline(pond, 0), pond.level - 8.0, 10.0, false)

func _bake_bounds(bounds: Rect2, mesh: NavigationMesh, bottom: float, top: float) -> AABB:
	# Snap both ends independently. The giant voxel size does not divide 150 m.
	var margin := mesh.border_size
	var south := snappedf(bounds.position.y, mesh.cell_size) - margin
	var north := snappedf(bounds.end.y, mesh.cell_size) + margin
	var west := snappedf(bounds.position.x, mesh.cell_size) - margin
	var east := snappedf(bounds.end.x, mesh.cell_size) + margin
	return AABB(Vector3(west, bottom, south), Vector3(east - west, top - bottom, north - south))

func _append_halo(source: NavigationMeshSourceGeometryData3D, bounds: Rect2, gradual: bool) -> void:
	# One ring of shared terrain triangles includes corners and preserves the
	# diagonal of the rendered mesh.
	var lattice := grid
	var halo := 1
	if grid.refined:
		lattice = grid.refined
		halo = 2
	var step := lattice.step_z
	var nx := roundi(bounds.size.x / step)
	var nz := roundi(bounds.size.y / step)
	var dx := bounds.size.x / nx
	var strips := [Rect2i(0, -halo, nx, halo), Rect2i(0, nz, nx, halo),
		Rect2i(-halo, -halo, halo, nz + 2 * halo), Rect2i(nx, -halo, halo, nz + 2 * halo)]
	var faces := PackedVector3Array()
	for strip: Rect2i in strips:
		var previous := PackedVector3Array()
		for j in range(strip.position.y, strip.end.y + 1):
			var row := PackedVector3Array()
			for i in range(strip.position.x, strip.end.x + 1):
				var x := bounds.position.x + i * dx
				var z := bounds.end.y - j * step
				row.append(Vector3(x, lattice.heights[(j + halo) * lattice.columns + i + halo], z))
				if gradual and i % 32 == 0 and slice_exhausted(): await _pause()
			if not previous.is_empty():
				for i in strip.size.x:
					faces.append_array([previous[i], row[i], row[i+1], previous[i], row[i+1], previous[i+1]])
			previous = row
	source.add_faces(faces, Transform3D.IDENTITY)

func _bake_navigation(nav: NavigationMesh, giant_nav: NavigationMesh, source: NavigationMeshSourceGeometryData3D) -> void:
	navigation_ready = false
	_regular_navigation_ready = false
	giant_navigation_ready = false
	giant_navigation.set_meta("pending_navigation_bake", giant_nav)
	NavigationServer3D.bake_from_source_geometry_data_async(giant_nav, source, _giant_navigation_baked.bind(giant_nav))
	navigation.set_meta("pending_navigation_bake", nav)
	NavigationServer3D.bake_from_source_geometry_data_async(nav, source, _navigation_baked.bind(nav))

func _append_neighbour_obstacles(source: NavigationMeshSourceGeometryData3D, mask: int) -> void:
	# Query the shared plan, not loaded neighbours: bake order must not change
	# walls at a seam. Physical segments still have exactly one owning chunk.
	for site in _neighbour_sites:
		# Read exterior collision without registering a second POI.
		var model := POIConfig.instantiate_site(site, false)
		if model == null: continue
		if model.has_method("_ready"): model._ready()
		_append_site_collision(source, model, site.building, mask)
		model.free()

func _append_site_collision(source: NavigationMeshSourceGeometryData3D, node: Node, pose: Transform3D, mask: int) -> void:
	if node.get_meta("navigation_movable", false): return
	if node is CollisionShape3D and not node.disabled:
		var body := node.get_parent() as StaticBody3D
		if body != null and body.collision_layer & mask:
			if node.shape is BoxShape3D:
				_append_box_faces(source, node.shape.size, pose)
			elif node.shape is ConcavePolygonShape3D:
				_append_seam_faces(source, node.shape.get_faces(), pose)
			if node.get_meta("navigation_solid", false):
				_append_solid_obstruction(source, node.shape, pose, node.get_meta("navigation_margins", SOLID_MARGINS))
	for child in node.get_children():
		_append_site_collision(source, child, pose * child.transform if child is Node3D else pose, mask)

func _append_seam_faces(source: NavigationMeshSourceGeometryData3D, faces: PackedVector3Array, pose: Transform3D) -> void:
	var north := -key.y * field.profile.chunk_length + 5.0
	var south := -(key.y + 1) * field.profile.chunk_length - 5.0
	var retained := PackedVector3Array()
	for index in range(0, faces.size(), 3):
		var a := pose * faces[index]
		var b := pose * faces[index + 1]
		var c := pose * faces[index + 2]
		# The bake clips intersecting triangles to its exact bounds.
		if minf(a.z, minf(b.z, c.z)) > north or maxf(a.z, maxf(b.z, c.z)) < south: continue
		retained.append(a)
		retained.append(b)
		retained.append(c)
	if not retained.is_empty(): source.add_faces(retained, Transform3D.IDENTITY)

## Nobody walks inside a solid or on top of it. `margins` reach below and above it; a piece
## of a shell with rooms has floors right there and brings its own.
const SOLID_MARGINS := Vector2(0.5, 0.5)

func _append_solid_obstruction(source: NavigationMeshSourceGeometryData3D, shape: Shape3D, pose: Transform3D, margins := SOLID_MARGINS) -> void:
	var outline := PackedVector3Array()
	var bounds: AABB
	if shape is BoxShape3D:
		for corner in [Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(1, 0, 1), Vector3(-1, 0, 1)]:
			outline.append(pose * (corner * shape.size * 0.5))
		bounds = pose * AABB(-shape.size * 0.5, shape.size)
	elif shape is ConvexPolygonShape3D:
		# Clipped relay shells are vertical prisms with paired bottom/top points.
		var points: PackedVector3Array = shape.points
		bounds = AABB(pose * points[0], Vector3.ZERO)
		for i in range(0, points.size(), 2):
			outline.append(pose * points[i])
			bounds = bounds.expand(pose * points[i]).expand(pose * points[i + 1])
	else: return
	source.add_projected_obstruction(outline, bounds.position.y - margins.x, maxf(bounds.size.y + margins.x + margins.y, 0.01), false)

func _append_box_faces(source: NavigationMeshSourceGeometryData3D, size: Vector3, pose: Transform3D) -> void:
	var corners := [Vector3(-1,-1,-1), Vector3(1,-1,-1), Vector3(1,1,-1), Vector3(-1,1,-1), Vector3(-1,-1,1), Vector3(1,-1,1), Vector3(1,1,1), Vector3(-1,1,1)]
	var faces := PackedVector3Array()
	for i in [0,1,2,0,2,3,4,6,5,4,7,6,3,2,6,3,6,7,0,5,1,0,4,5,0,3,7,0,7,4,1,5,6,1,6,2]:
		faces.append(corners[i] * size * 0.5)
	source.add_faces(faces, pose)

func _navigation_baked(nav: NavigationMesh) -> void:
	if _rebake_overlap(nav, _navigation_source, _navigation_baked): return
	NavigationSeams.align(nav, grid)
	_queue_navigation_publication(navigation, nav, false)

func _giant_navigation_baked(nav: NavigationMesh) -> void:
	if _rebake_overlap(nav, _navigation_source, _giant_navigation_baked): return
	NavigationSeams.align(nav, grid, NavigationSeams.GIANT_LARGEST)
	_queue_navigation_publication(giant_navigation, nav, true)

## Adds or drops the tile's trunkless giant ground. Returns true if it started a bake.
func want_charge_navigation(wanted: bool) -> bool:
	_charge_wanted = wanted
	if not wanted:
		_charge_source = null
		if charge_navigation != null: charge_navigation.queue_free()
		charge_navigation = null
		return false
	# Fallen trees change nothing here; only a full build replaces the ground.
	if charge_navigation_baking or not navigation_ready or _charge_source == _navigation_source: return false
	var trunks: Array[int] = _removed_tree_indices.duplicate()
	trunks.append_array(_tree_index_starts.values())
	trunks.sort()
	var indices := PackedInt32Array()
	var start := 0
	for trunk in trunks:
		indices.append_array(_navigation_indices.slice(start, trunk))
		start = trunk + TREE_INDEX_COUNT
	indices.append_array(_navigation_indices.slice(start))
	var source := NavigationMeshSourceGeometryData3D.new()
	source.set_vertices(_navigation_source.get_vertices())
	source.set_indices(indices)
	source.set_projected_obstructions(_navigation_source.get_projected_obstructions())
	_charge_source = _navigation_source
	charge_navigation_baking = true
	var nav: NavigationMesh = giant_navigation.navigation_mesh.duplicate()
	# Retiring worlds find unfinished bakes through this marker on a region.
	_charge_bake = NavigationRegion3D.new()
	_charge_bake.name = "ChargeNavigationBake"
	_charge_bake.enabled = false
	_charge_bake.set_meta("pending_navigation_bake", nav)
	_charge_bake.set_navigation_map(get_parent().charge_navigation_map)
	add_child(_charge_bake)
	NavigationServer3D.bake_from_source_geometry_data_async(nav, source, _charge_navigation_baked.bind(nav, source, _charge_source))
	return true

func _charge_navigation_baked(nav: NavigationMesh, source: NavigationMeshSourceGeometryData3D, build: NavigationMeshSourceGeometryData3D) -> void:
	if _rebake_overlap(nav, source, _charge_navigation_baked.bind(source, build)): return
	charge_navigation_baking = false
	_charge_bake.queue_free()
	if not _charge_wanted or build != _charge_source: return
	NavigationSeams.align(nav, grid, NavigationSeams.GIANT_LARGEST)
	if charge_navigation != null: charge_navigation.queue_free()
	# A fresh region that already holds its mesh needs no upload handshake.
	charge_navigation = NavigationRegion3D.new()
	charge_navigation.name = "ChargeNavigationRegion"
	charge_navigation.use_edge_connections = false
	charge_navigation.navigation_mesh = nav
	charge_navigation.set_navigation_map(get_parent().charge_navigation_map)
	add_child(charge_navigation)

## Tight height tolerances occasionally make Recast emit overlapping detail
## triangles, and no tolerance that still follows a dirt road avoids it on
## every tile. Bake such a tile again from its walkable contour alone.
func _rebake_overlap(nav: NavigationMesh, source: NavigationMeshSourceGeometryData3D, baked: Callable) -> bool:
	if nav.detail_sample_max_error >= CONTOUR_ONLY_ERROR or not has_overlapping_edges(nav): return false
	nav.detail_sample_max_error = CONTOUR_ONLY_ERROR
	NavigationServer3D.bake_from_source_geometry_data_async(nav, source, baked.bind(nav))
	return true

## Whether more than two polygons share an edge, which navigation maps reject.
static func has_overlapping_edges(nav: NavigationMesh) -> bool:
	var owners := {}
	for i in nav.get_polygon_count():
		var face := nav.get_polygon(i)
		var from := face[-1]
		for to in face:
			var edge := mini(from, to) << 32 | maxi(from, to)
			var count: int = owners.get(edge, 0) + 1
			if count > 2: return true
			owners[edge] = count
			from = to
	return false

func _queue_navigation_publication(region: NavigationRegion3D, nav: NavigationMesh, giant: bool) -> void:
	if not is_instance_valid(region): return
	region.remove_meta("pending_navigation_bake")
	var probe := Vector3.ZERO
	if nav.get_polygon_count() > 0:
		# The map fans polygons into triangles, and terrain ones are not flat.
		# Only a point inside one of those triangles is surely on the surface.
		var polygon := nav.get_polygon(0)
		var vertices := nav.get_vertices()
		probe = (vertices[polygon[0]] + vertices[polygon[1]] + vertices[polygon[2]]) / 3.0
	_navigation_publications.append({"region": region, "mesh": nav, "giant": giant, "before": -1, "probe": probe, "map": RID(), "iteration": -1})
	if is_inside_tree() and not get_tree().process_frame.is_connected(_poll_navigation_publications):
		get_tree().process_frame.connect(_poll_navigation_publications)

func _poll_navigation_publications() -> void:
	for pending: Dictionary in _navigation_publications.duplicate():
		var region: NavigationRegion3D = pending.region
		var rid := region.get_region_rid()
		var region_iteration := NavigationServer3D.region_get_iteration_id(rid)
		if pending.before < 0:
			# Godot can lose a mesh edit made while the initial empty region's
			# async upload is still building. Finish that upload before editing it.
			if region_iteration == 0: continue
			pending.before = region_iteration
			region.navigation_mesh = pending.mesh.duplicate()
			continue
		if region_iteration <= pending.before: continue
		if pending.mesh.get_polygon_count() > 0:
			if NavigationServer3D.region_get_bounds(rid).size == Vector3.ZERO: continue
			# Checkpoint transfer can replace the normal World3D map. Check the
			# current RID, and scan each published map iteration only once.
			var map := region.get_navigation_map()
			var iteration := NavigationServer3D.map_get_iteration_id(map) if map.is_valid() else 0
			if iteration == 0 or (map == pending.map and iteration == pending.iteration): continue
			pending.map = map
			pending.iteration = iteration
			if not NavigationServer3D.map_get_closest_point_owner(map, pending.probe).is_valid(): continue
			if NavigationServer3D.map_get_closest_point(map, pending.probe).distance_to(pending.probe) > 2.0: continue
		timing["giant" if pending.giant else "ordinary"] = Time.get_ticks_usec()
		if pending.giant: giant_navigation_ready = true
		else: _regular_navigation_ready = true
		_navigation_publications.erase(pending)
		_finish_navigation()
	if _navigation_publications.is_empty():
		get_tree().process_frame.disconnect(_poll_navigation_publications)

func _finish_navigation() -> void:
	if not _regular_navigation_ready or not giant_navigation_ready: return
	navigation_ready = true
	_spawn_road_monsters()
	if _navigation_dirty: _schedule_navigation_rebuild()

func _stabilize_support_names(node: Node) -> void:
	for index in range(node.get_child_count()):
		var child := node.get_child(index)
		if str(child.name).begins_with("@"): child.name = "Anchor_%d" % index
		_stabilize_support_names(child)

func activate_deferred_actors(spawn_new: bool) -> void:
	if not actors_deferred: return
	actors_deferred = false
	set_meta("skip_actors", not spawn_new)
	_spawn_road_monsters()

func _spawn_road_monsters() -> void:
	# The shared once-only latch also owns loose barrels and the loot of blockades. They must not be
	# rebuilt with static chunk geometry after pickup, explosion or a rebake.
	if actors_deferred or not navigation_ready or _road_monsters_spawned or road_spawns.is_empty(): return
	_road_monsters_spawned = true
	if get_meta("skip_actors", false): return
	var container := WorldEntities.get_container(self)
	if container == null: return
	for index in range(road_spawns.monsters.size()):
		if StartRun.quiet(get_parent().get_parent()): break
		var point: Vector3 = road_spawns.monsters[index]
		var path: String = road_spawns.monster_scenes[index]
		var monster: Node3D = load(path).instantiate()
		container.add_child(monster)
		monster.global_position = point - Vector3.UP * 0.5 if monster is BarrelMan else point
		var yaws: Array = road_spawns.get("monster_yaws", [])
		if index < yaws.size(): monster.global_rotation.y = float(yaws[index])
	for placement: Dictionary in road_spawns.get("barrels", []) + road_spawns.get("loot", []): _lay_out(placement, container)
	for floors in _stocked: _goods.append_array(floors.loot(field))
	if not _goods.is_empty() and _sliced: get_tree().process_frame.connect(_lay_out_some)
	else: lay_out_goods()

static func _lay_out(placement: Dictionary, container: Node) -> Item:
	var item: Item = load(placement.scene).instantiate()
	item.restore_item_state({"id": placement.id})
	container.add_child(item)
	# A battery is filled on entering the tree, and then keeps its own copy of the name.
	var state := item.capture_item_state()
	ItemState.set_identity(state, placement.id)
	item.restore_item_state(state)
	if placement.get("found", false): item.apply_found_state(placement.id)
	item.global_transform = placement.transform
	return item

const GOODS_PER_FRAME := 2

## A station holds dozens of supplies, too many for one frame on the road.
func _lay_out_some() -> void:
	lay_out_goods(GOODS_PER_FRAME)
	if _goods.is_empty(): get_tree().process_frame.disconnect(_lay_out_some)

## Lays out what is left of them, all at once before the tile goes.
func lay_out_goods(most := 1000) -> void:
	if not _road_monsters_spawned or get_meta("skip_actors", false): return
	for index in mini(most, _goods.size()): _lay_out(_goods.pop_back(), WorldEntities.get_container(self))

## The terrain itself clips the waterline. Own only interior cells, but include
## the one-cell halo in both navigation layers' deep-water exclusion spans.
static func _water(lattice: TerrainGrid, spans: Array[AABB]) -> Array:
	var lakes := lattice.lake_levels
	var deep_level := WorldField.RIVER_LEVEL
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wet := false
	var stride := lattice.columns
	var h := lattice.heights
	for j in lattice.rows - 1:
		var start := -1
		var z := lattice.z0 - j * lattice.step_z
		for i in stride - 1:
			var a := j * stride + i
			var b := a + stride
			var lowest := minf(minf(h[a], h[a+1]), minf(h[b], h[b+1]))
			var level := WorldField.RIVER_LEVEL
			if not lakes.is_empty():
				level = maxf(maxf(lakes[a], lakes[a+1]), maxf(lakes[b], lakes[b+1]))
			var deep := lowest < level - WorldField.FORD_DEPTH
			if deep and start < 0:
				start = i
				deep_level = level
			if start >= 0 and (not deep or i == stride - 2):
				var end := i + 1 if deep else i
				spans.append(AABB(Vector3(lattice.x0 + start * lattice.step_x, deep_level - 8.0, z - lattice.step_z),
					Vector3((end - start) * lattice.step_x, 8.1, lattice.step_z)))
				start = -1
			if lowest >= level or i == 0 or i == stride - 2 or j == 0 or j == lattice.rows - 2: continue
			wet = true
			for k in [a, b, b+1, a, b+1, a+1]:
				var x := lattice.x0 + (i if k == a or k == b else i + 1) * lattice.step_x
				st.set_normal(Vector3.UP)
				st.set_uv(Vector2(x * 0.04, clampf(level - h[k], 0, 0.5)))
				if not lakes.is_empty(): st.set_uv2(Vector2(1.0 if level != WorldField.RIVER_LEVEL else 0.0, 0))
				st.add_vertex(Vector3(x, level, z if k < b else z - lattice.step_z))
	return st.commit_to_arrays() if wet else []
