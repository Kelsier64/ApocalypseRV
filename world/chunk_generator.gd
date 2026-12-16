extends Node3D
class_name ChunkGenerator
## Fixed world-grid band. Roads curve inside it; the band never rotates.
const TERRAIN_V14 = preload("res://world/terrain/terrain_v14.gdshader")
const SLICE_BUDGET_USEC := 4000
var field: WorldField
var layout := ChunkLayout.new()
var key := Vector2i.ZERO
var timing := {}
var band: int:
	get: return key.y
	set(value): key.y = value
var sites: Array[Dictionary] = []
var pending_walk_ins: Array[Dictionary] = []
var walk_in_support_keys: Dictionary = {}
var decoration_positions: Array[Vector3] = []
var build_ms: float = 0.0
var worker_build_ms: float = 0.0
var max_slice_ms: float = 0.0
var _slice_start: int
var navigation: NavigationRegion3D
var navigation_ready := false
var giant_navigation: NavigationRegion3D
var giant_navigation_ready := true
var actors_deferred := false
var _regular_navigation_ready := false
var _terrain: MeshInstance3D
var road_spawns: Dictionary = {}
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

func _enter_tree() -> void:
	if not _navigation_publications.is_empty() and not get_tree().process_frame.is_connected(_poll_navigation_publications):
		get_tree().process_frame.connect(_poll_navigation_publications)

func _exit_tree() -> void:
	if get_tree().process_frame.is_connected(_poll_navigation_publications):
		get_tree().process_frame.disconnect(_poll_navigation_publications)

func generate(data: WorldField, index: int, spawner: POISpawner, gradual: bool = false) -> void:
	_slice_start = Time.get_ticks_usec()
	field = data
	band = index
	name = "TerrainBand_%d" % band
	var ground := await _ground_for_band(gradual)
	sites = ground.sites
	# Hold loaded PackedScenes through construction so the spawner's normal
	# ResourceLoader lookup reuses them, including their textures and meshes.
	var site_scenes := {}
	var facade_jobs := {}
	if gradual:
		for site in sites:
			var definition := POIConfig.definition_for_site(site)
			if definition != null and definition.exterior == PoiDefinition.Exterior.RELAY:
				facade_jobs[site.id] = _start_worker(get_tree(), ModularMegashelter.visuals_job(site.exterior_plan), "Megashelter facade")
			if definition == null or site_scenes.has(definition.scene_path): continue
			var result := {}
			site_scenes[definition.scene_path] = result
			_load_site_scene(definition.scene_path, get_tree(), result)
	await _build_ground(gradual, ground)
	if gradual:
		await _pause()
	_build_road()
	if gradual and slice_exhausted(): await _pause()
	await TerrainCrossings.build(self, gradual)
	if gradual and slice_exhausted(): await _pause()
	RoadsideStreetlights.build(field, band, $RoadSafety)
	road_spawns = RoadSpawns.plan(field, band)
	RoadSpawns.build_static(self, road_spawns)
	if gradual and slice_exhausted(): await _pause()
	for result: Dictionary in site_scenes.values():
		while result.is_empty(): await _pause()
	for site in sites:
		if gradual and slice_exhausted(): await _pause()
		var sliced_exterior := facade_jobs.has(site.id)
		var site_start := Time.get_ticks_usec()
		var exterior := _build_site(site, spawner, not sliced_exterior)
		if "--profile-streaming" in OS.get_cmdline_user_args():
			print("STREAM_SITE id=%s ms=%.2f" % [site.id, (Time.get_ticks_usec() - site_start) / 1000.0])
		if sliced_exterior and exterior != null:
			await exterior.build_visuals_gradual(self, facade_jobs[site.id])
		if gradual and slice_exhausted(): await _pause()
	await FeatureBuilder.build(self, gradual)
	if gradual: await _pause()
	await ForestScenery.build(self, gradual)
	await ScatterScenery.build(self, gradual)
	if gradual:
		await _pause()
	await _build_navigation(gradual)
	_stabilize_support_names(self)
	_spawn_actors()
	ForestFog.build(self)
	_measure_slice()

static func _load_site_scene(path: String, tree: SceneTree, result: Dictionary) -> void:
	# Godot 4.7's dummy renderer cannot allocate mesh RIDs concurrently with
	# chunk construction (godotengine/godot#121949).
	if DisplayServer.get_name() == "headless":
		result.scene = ResourceLoader.load(path, "PackedScene") as PackedScene
		return
	# Drain the load even if a world transition frees the requesting band.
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

func _ground_for_band(gradual: bool) -> Dictionary:
	if not gradual: return _prepare_ground(field, band)
	var sampler := WorldField.new(field.world_seed, field.profile)
	sampler.merge_surface_plans(field)
	var ground: Dictionary = await _await_worker(_start_worker(get_tree(), _prepare_ground.bind(sampler, band), "Chunk ground"))
	field.merge_surface_plans(sampler)
	return ground

static func _prepare_ground(field: WorldField, band: int) -> Dictionary:
	var bounds := ChunkLayout.new().rect(Vector2i(0, band), field.profile)
	return _sample_ground(field, bounds, field.stops_in_band(band))

static func _sample_ground(field: WorldField, bounds: Rect2, sites: Array[Dictionary], square := false) -> Dictionary:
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
	var grid := TerrainGrid.from_samples(rows, bounds.position.x - step_x, z0 + step, step_x, step, square)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	if field is OpenWorldField:
		st.set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT)
		st.set_custom_format(1, SurfaceTool.CUSTOM_RG_FLOAT)
	for j in range(nz + 1):
		var base_color := field.landforms.color_at(-z0 + j * step)
		for i in range(nx + 1):
			var sample: Dictionary = rows[j + 1][i + 1]
			var normal := Vector3((float(rows[j + 1][i].height) - float(rows[j + 1][i + 2].height)) * step / step_x, 2.0 * step, float(rows[j + 2][i + 1].height) - float(rows[j][i + 1].height)).normalized()
			var color := base_color
			if field is OpenWorldField and not is_finite(float(sample.water_height)):
				var point := Vector2(bounds.position.x + i * step_x, z0 - j * step)
				color = field.ground_tint(point, sample, Vector2(normal.x, normal.z).length() / normal.y)
			else:
				if is_finite(float(sample.water_height)): color = Color("454e43")
				color = color.lerp(Color("716b54"), float(sample.river_bank) * 0.72)
			# Alpha carries the dirt-track distance to the terrain shader (1 = none).
			color.a = float(sample.track)
			st.set_normal(normal)
			st.set_color(color)
			if field is OpenWorldField:
				st.set_custom(0, sample.road.get("edges", Color(12, 12, 12, 0)))
				st.set_custom(1, field.track_data(Vector2(bounds.position.x + i * step_x, z0 - j * step), sample))
			st.set_uv(Vector2(sample.gravel, sample.river_bank))
			st.set_uv2(field.surface_weights(sample))
			st.add_vertex(Vector3(bounds.position.x + i * step_x, sample.height, z0 - j * step))
	if square and field is OpenWorldField:
		preload("res://world/terrain/open_tracks.gd").refine(field, rows, grid, st)
	if grid.refined: return {"sites": sites, "grid": grid, "arrays": st.commit_to_arrays()}
	for j in range(nz):
		for i in range(nx):
			var a := j * (nx + 1) + i
			var b := a + nx + 1
			var indices := [a, b, b+1, a, b+1, a+1] if square else [a, b, a+1, a+1, b, b+1]
			for v in indices: st.add_index(v)
	return {"sites": sites, "grid": grid, "arrays": st.commit_to_arrays()}

func _build_ground(gradual: bool, ground: Dictionary = {}) -> void:
	if ground.is_empty(): ground = await _ground_for_band(gradual)
	grid = ground.grid
	var mesh := ArrayMesh.new()
	var flags := 0
	if field is OpenWorldField:
		flags = (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
			| Mesh.ARRAY_CUSTOM_RG_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, ground.arrays, [], {}, flags)
	if gradual and slice_exhausted(): await _pause()
	_terrain = _mesh(mesh, "Ground", not layout.square)
	if layout.square: _build_height_collision()
	timing.collision = Time.get_ticks_usec()
	var mat := ShaderMaterial.new()
	mat.shader = TERRAIN_V14
	if field is OpenWorldField: mat.set_shader_parameter("open_roads", true)
	mat.set_shader_parameter("ground_texture", preload("res://assets/materials/industrial/forest_floor.png"))
	_terrain.material_override = mat
	if gradual: await _pause()
	if not layout.square: await _build_distant_sides(gradual)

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
	shape.map_data = heights
	var collider := CollisionShape3D.new()
	collider.shape = shape
	var center := layout.rect(key, field.profile).get_center()
	collider.position = Vector3(center.x, 0, center.y)
	collider.scale = Vector3(lattice.step_x, 1, lattice.step_z)
	var body := StaticBody3D.new()
	body.add_child(collider)
	_terrain.add_child(body)

func _build_distant_sides(gradual: bool) -> void:
	var river_detail := not field.landforms.rivers_near(-(band + 0.5) * 150.0, 190.0).is_empty()
	for side in [-1.0, 1.0]:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var edge := field.profile.terrain_half_width
		var columns := [edge, edge + 30, edge + 90, edge + 210, edge + 450, edge + 810]
		if river_detail:
			# A 360m-wide far triangle cannot represent a 40m river. Keep the
			# same banks beyond the collision boundary, on a shared 12m grid.
			columns = []
			for i in range(ceili(810.0 / 12.0)):
				columns.append(edge + i * 12.0)
			columns.append(edge + 810.0)
		var stride := columns.size()
		for j in range(51):
			var z := -band * 150.0 - j * 3.0
			for x in columns:
				var sample := field.surface(x * side, z)
				var color := field.landforms.color_at(-z)
				if is_finite(float(sample.water_height)): color = Color("454e43")
				st.set_color(color.lerp(Color("716b54"), float(sample.river_bank) * 0.72))
				st.set_uv(Vector2(sample.gravel, sample.river_bank))
				st.set_uv2(field.landforms.material_weights(sample.appearance))
				st.add_vertex(Vector3(x * side, sample.height, z))
				if gradual and slice_exhausted(): await _pause()
			if gradual and slice_exhausted(): await _pause()
		for j in range(50):
			for i in range(stride - 1):
				var a := j * stride + i
				var indices := [a, a + stride, a + 1, a + 1, a + stride, a + stride + 1] if side > 0 else [a, a + 1, a + stride, a + 1, a + stride + 1, a + stride]
				for v in indices:
					st.add_index(v)
		st.generate_normals()
		var title := "DistantTerrainLeft" if side < 0.0 else "DistantTerrainRight"
		var node := _mesh(st.commit(), title, false)
		node.material_override = _terrain.material_override
		if gradual:
			await _pause()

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

func _build_road() -> void:
	var road := _mesh(RoadDetails.surface_mesh(field, band), "Road", true)
	road.material_override = RoadDetails.surface_material()
	RoadDetails.build(self)

func _place_module(kind: String, point: Vector3, orientation: Basis = Basis.IDENTITY) -> Node3D:
	var node := RoadsideKit.instantiate_module(kind)
	node.transform = Transform3D(orientation, Vector3(point.x, field.height_at(point.x, point.z), point.z))
	add_child(node)
	return node

func _build_site(site: Dictionary, spawner: POISpawner, include_visuals: bool = true) -> Node3D:
	var exterior: Node3D
	if site.kind in ["entrance", "walk_in"]:
		exterior = spawner.spawn_site(site, self, include_visuals)
		if exterior != null and site.kind == "walk_in":
			pending_walk_ins.append(site)
			var required := WalkInSites.salvage_support_keys(exterior, layout, field.profile)
			required.erase(key)
			if not required.is_empty(): walk_in_support_keys[site.id] = required
	else:
		_place_module(site.kind, site.building.origin, site.building.basis)
	# Standalone entrances and wild sites have no road advertising or approach.
	if layout.square or site.get("placement", "roadside") == "off_road" or site.kind == "entrance": return exterior
	var sign_pos: Vector3 = site.road * Vector3(float(site.side) * 12.0, 0, 21.0)
	_place_module("sign", sign_pos, site.road.basis)
	for side in [-1.0, 1.0]:
		var point: Vector3 = site.frame * Vector3(side * 6.2, 0.05, 0)
		var stripe := RoadsideKit.part(self, Vector3(0.15, 0.03, 24), point, Color(0.72, 0.64, 0.43))
		stripe.basis = site.frame.basis
	for i in range(3):
		var point: Vector3 = site.building * Vector3(0, 0.06, 7.5 + i)
		var stripe := RoadsideKit.part(self, Vector3(2, 0.03, 0.25), point, Color(0.70, 0.65, 0.49))
		stripe.basis = site.building.basis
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
	# A runtime rebake can outlive the 16-band placement cache. Recreate the
	# same neighbour plans before capturing seam obstacles, just as at startup.
	var neighbours := layout.neighbours(key)
	for neighbour in neighbours:
		if not layout.square: await ForestScenery.prepare(self, neighbour.y, gradual)
	var nav := NavigationMesh.new()
	nav.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nav.geometry_collision_mask &= ~TreeImpact.SHRUB_LAYER
	nav.agent_height = 2.0
	nav.agent_radius = 0.5
	nav.agent_max_climb = 0.25
	nav.agent_max_slope = 40.0
	nav.cell_size = 0.25
	nav.cell_height = 0.25
	# Sub-metre ground noise should not introduce near-collinear detail
	# triangles into the already walkable voxel contour.
	nav.detail_sample_max_error = 64.0
	if self is OpenWorldChunk:
		# Follow the road profile instead of interpolating from distant banks.
		# Allow two extra voxels on dirt to avoid near-coincident detail edges.
		if self.has_crossing: nav.detail_sample_max_error = 2.0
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
	# The asphalt is only 7cm above the sculpted ground. Voxelizing both
	# creates duplicate raster edges; use the ground once for navigation.
	var road_body := get_node("Road").get_child(0) as StaticBody3D if has_node("Road") else null
	if road_body: road_body.collision_layer = 0
	# Moving leaves block physics, but their doorways remain in the static bake.
	var gate_layers: Dictionary = {}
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
		elif building.get_meta("poi_definition_id", "") == &"orientation_shelter":
			for leaf: CollisionObject3D in building.find_children("*", "CollisionObject3D", true, false):
				if not leaf.get_meta("navigation_movable", false): continue
				gate_layers[leaf] = leaf.collision_layer
				leaf.collision_layer = 0
	var trunks := get_node_or_null("ForestTrunks") as ForestTrunks
	if trunks == null:
		NavigationServer3D.parse_source_geometry_data(nav, source, self)
	else:
		# Emit the same box arrays at the same point in the traversal as the
		# engine's static-body parser, with an index span for each tree ID.
		var box := BoxMesh.new()
		box.size = Vector3(0.7, 1.0, 0.7)
		var parser := NavigationServer3D.source_geometry_parser_create()
		NavigationServer3D.source_geometry_parser_set_callback(parser, _parse_trunks.bind(trunks, box.get_mesh_arrays()))
		var trunk_layer := trunks.collision_layer
		trunks.collision_layer = 0
		NavigationServer3D.parse_source_geometry_data(nav, source, self)
		trunks.collision_layer = trunk_layer
		NavigationServer3D.source_geometry_parser_set_callback(parser, Callable())
		NavigationServer3D.free_rid(parser)
	_append_water_obstacles(source)
	# Closed mesh shells alone can leave terrain navigation underneath them.
	# Authored solid decorative volumes explicitly remove that interior space.
	for building in get_children():
		if not building.get_meta("navigation_solid_geometry", false) and building.get_meta("poi_definition_id", "") not in [&"starting_shelter", &"tutorial_shelter", &"orientation_shelter"]: continue
		for shape in building.find_children("*", "CollisionShape3D", true, false):
			if shape.get_meta("navigation_solid", false) and shape.shape is BoxShape3D and not shape.disabled:
				_append_solid_box_obstruction(source, shape.shape.size, global_transform.affine_inverse() * shape.global_transform)
	for leaf in gate_layers: leaf.collision_layer = gate_layers[leaf]
	if road_body: road_body.collision_layer = 1
	if gradual: await _pause()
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
			_append_box_faces(source, Vector3(0.7, tree.height, 0.7), Transform3D(Basis.IDENTITY, tree.point + Vector3.UP * tree.height * 0.5))
	# Mountain roads can rise above the old fixed 150m ceiling. Derive only
	# the vertical bake extent from the complete collision/halo/obstacle source.
	# Shared voxel-aligned heights keep neighbouring bands on the same lattice.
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

func _append_water_obstacles(source: NavigationMeshSourceGeometryData3D) -> void:
	if layout.square: return
	TerrainCrossings.navigation_obstacles(field, band, source)
	field.features.navigation_obstacles(band, source)

func _seam_trees(neighbour: Vector2i) -> Array[Dictionary]:
	return ForestScenery.trees(field, neighbour.y)

func _bake_bounds(bounds: Rect2, mesh: NavigationMesh, bottom: float, top: float) -> AABB:
	# Snap both ends independently. The giant voxel size does not divide 150 m.
	var margin := mesh.border_size
	var south := snappedf(bounds.position.y, mesh.cell_size) - margin
	var north := snappedf(bounds.end.y, mesh.cell_size) + margin
	var west := snappedf(bounds.position.x, mesh.cell_size) - margin if layout.square else bounds.position.x
	var east := snappedf(bounds.end.x, mesh.cell_size) + margin if layout.square else bounds.end.x
	return AABB(Vector3(west, bottom, south), Vector3(east - west, top - bottom, north - south))

func _append_halo(source: NavigationMeshSourceGeometryData3D, bounds: Rect2, gradual: bool) -> void:
	# One ring of shared terrain triangles includes corners and preserves the
	# diagonal of the rendered mesh. Highway side boundaries remain closed.
	var lattice := grid
	var halo := 1
	if layout.square and grid.refined:
		lattice = grid.refined
		halo = 2
	var step := lattice.step_z if layout.square else field.profile.terrain_step
	var nx := roundi(bounds.size.x / step)
	var nz := roundi(bounds.size.y / step)
	var dx := bounds.size.x / nx
	var strips := [Rect2i(0, -halo, nx, halo), Rect2i(0, nz, nx, halo)]
	if layout.square:
		strips.append(Rect2i(-halo, -halo, halo, nz + 2 * halo))
		strips.append(Rect2i(nx, -halo, halo, nz + 2 * halo))
	var faces := PackedVector3Array()
	for strip: Rect2i in strips:
		var previous := PackedVector3Array()
		for j in range(strip.position.y, strip.end.y + 1):
			var row := PackedVector3Array()
			for i in range(strip.position.x, strip.end.x + 1):
				var x := bounds.position.x + i * dx
				var z := bounds.end.y - j * step
				var height := lattice.heights[(j + halo) * lattice.columns + i + halo] if layout.square else field.height_at(x, z)
				row.append(Vector3(x, height, z))
				if gradual and i % 32 == 0 and slice_exhausted(): await _pause()
			if not previous.is_empty():
				for i in strip.size.x:
					if layout.square:
						faces.append_array([previous[i], row[i], row[i+1], previous[i], row[i+1], previous[i+1]])
					else:
						faces.append_array([previous[i], row[i], previous[i+1], previous[i+1], row[i], row[i+1]])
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
	for site in field.sites_at_tile(key):
		if layout.square:
			if layout.at(site.building.origin, field.profile) == key: continue
			if key not in layout.covering(site.bounds.grow(5.0), field.profile): continue
		elif floori(float(site.s) / 150.0) == band: continue
		if site.has("bounds") and (site.bounds.position.z > -band * 150.0 + 5 or site.bounds.end.z < -(band + 1) * 150.0 - 5): continue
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
				if node.get_meta("navigation_solid", false):
					_append_solid_box_obstruction(source, node.shape.size, pose)
			elif node.shape is ConcavePolygonShape3D:
				_append_seam_faces(source, node.shape.get_faces(), pose)
	for child in node.get_children():
		_append_site_collision(source, child, pose * child.transform if child is Node3D else pose, mask)

func _append_seam_faces(source: NavigationMeshSourceGeometryData3D, faces: PackedVector3Array, pose: Transform3D) -> void:
	var north := -band * field.profile.chunk_length + 5.0
	var south := -(band + 1) * field.profile.chunk_length - 5.0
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

func _append_solid_box_obstruction(source: NavigationMeshSourceGeometryData3D, size: Vector3, pose: Transform3D) -> void:
	# These authored volumes are upright boxes; rotation around Y is supported.
	var outline := PackedVector3Array()
	for corner in [Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(1, 0, 1), Vector3(-1, 0, 1)]:
		outline.append(pose * (corner * size * 0.5))
	var bounds := pose * AABB(-size * 0.5, size)
	source.add_projected_obstruction(outline, bounds.position.y - 0.5, bounds.size.y + 1.0, false)

func _append_box_faces(source: NavigationMeshSourceGeometryData3D, size: Vector3, pose: Transform3D) -> void:
	var corners := [Vector3(-1,-1,-1), Vector3(1,-1,-1), Vector3(1,1,-1), Vector3(-1,1,-1), Vector3(-1,-1,1), Vector3(1,-1,1), Vector3(1,1,1), Vector3(-1,1,1)]
	var faces := PackedVector3Array()
	for i in [0,1,2,0,2,3,4,6,5,4,7,6,3,2,6,3,6,7,0,5,1,0,4,5,0,3,7,0,7,4,1,5,6,1,6,2]:
		faces.append(corners[i] * size * 0.5)
	source.add_faces(faces, pose)

func _navigation_baked(nav: NavigationMesh) -> void:
	_queue_navigation_publication(navigation, nav, false)

func _giant_navigation_baked(nav: NavigationMesh) -> void:
	_queue_navigation_publication(giant_navigation, nav, true)

func _queue_navigation_publication(region: NavigationRegion3D, nav: NavigationMesh, giant: bool) -> void:
	if not is_instance_valid(region): return
	region.remove_meta("pending_navigation_bake")
	var probe := Vector3.ZERO
	if nav.get_polygon_count() > 0:
		var polygon := nav.get_polygon(0)
		var vertices := nav.get_vertices()
		for index in polygon: probe += vertices[index]
		probe /= polygon.size()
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
	_spawn_actors()
	_spawn_road_monsters()

func _spawn_actors() -> void:
	if actors_deferred: return
	var container := WorldEntities.get_container(self)
	if container == null:
		container = self
	for site in sites:
		if site.kind in ["walk_in", "entrance"] or get_meta("skip_actors", false):
			continue
		var loot := field.loot_plan(int(site.index))
		for i in range(loot.size()):
			var prop: Item = load(loot[i]).instantiate()
			var point: Vector3 = site.building * Vector3(-2.0 + i * 2.0, 0, 4.5)
			point.y = field.height_at(point.x, point.z) + 0.8
			prop.position = point
			container.add_child(prop)

func _spawn_road_monsters() -> void:
	# The shared once-only latch also owns loose barrels. They must not be
	# rebuilt with static chunk geometry after pickup, explosion or a rebake.
	if actors_deferred or not navigation_ready or _road_monsters_spawned or road_spawns.is_empty(): return
	_road_monsters_spawned = true
	if get_meta("skip_actors", false): return
	var container := WorldEntities.get_container(self)
	if container == null: return
	for index in range(road_spawns.monsters.size()):
		var point: Vector3 = road_spawns.monsters[index]
		var path: String = road_spawns.monster_scenes[index]
		var monster: Node3D = load(path).instantiate()
		container.add_child(monster)
		monster.global_position = point - Vector3.UP * 0.5 if monster is BarrelMan else point
		var yaws: Array = road_spawns.get("monster_yaws", [])
		if index < yaws.size(): monster.global_rotation.y = float(yaws[index])
	var barrels: Array = road_spawns.get("barrels", [])
	for index in range(barrels.size()):
		var placement: Dictionary = barrels[index]
		var barrel: Item = load(placement.scene).instantiate()
		var fallback := "road:%d:%d:%d:barrel:%d" % [field.profile.generation_version, field.world_seed, band, index]
		barrel.restore_item_state({"id": placement.get("id", fallback)})
		container.add_child(barrel)
		barrel.global_transform = placement.transform
