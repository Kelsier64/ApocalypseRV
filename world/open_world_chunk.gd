extends ChunkGenerator
class_name OpenWorldChunk
## One square of the open terrain. Construct only the layers already planned.
var has_crossing := false
var _decks: Array[Dictionary] = []
var _deep_spans: Array[Rect2] = []

func generate(data: WorldField, _index: int, spawner: POISpawner, gradual := false) -> void:
	_slice_start = Time.get_ticks_usec()
	field = data
	var world := data as OpenWorldField
	name = "Open_%d_%d" % [key.x, key.y]
	var planned: Dictionary
	if gradual:
		# A worker owns its surface/region caches. Share only immutable site and tree plans.
		var sampler := OpenWorldField.new(world.world_seed, world.profile)
		sampler.locations.reuse(world.locations)
		for neighbour in layout.neighbours(key):
			if world.forest_cache.has(neighbour): sampler.remember_trees(neighbour, world.forest_cache[neighbour])
		planned = await _await_worker(_start_worker(get_tree(), plan.bind(sampler, key), "Open terrain"))
		world.locations.reuse(sampler.locations)
		for cell: Vector2i in sampler.forest_cache: world.remember_trees(cell, sampler.forest_cache[cell])
	else:
		planned = plan(world, key)
	sites = planned.sites
	await _build_ground(gradual, planned)
	_deep_spans = planned.deep
	if not planned.water.is_empty():
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, planned.water)
		var node := _mesh(mesh, "RiverWater", false)
		var material := ShaderMaterial.new()
		material.shader = TerrainCrossings.WATER
		node.material_override = material
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	has_crossing = planned.has_crossing
	_decks = planned.decks
	for deck in _decks:
		if deck.owned: OpenCrossings.build(self, deck.road, deck.span)
	road_spawns = planned.roadside.events
	RoadSpawns.build_static(self, road_spawns)
	OpenRoadside.build(self, planned.roadside)
	for site in sites:
		var sliced: bool = gradual and site.plan.definition.exterior == PoiDefinition.Exterior.RELAY
		if sliced: site.exterior_plan = MegashelterPlan.generate(site.seed)
		var building := _build_site(site, spawner, not sliced)
		if sliced and building != null:
			var job := _start_worker(get_tree(), ModularMegashelter.visuals_job(site.exterior_plan), "Relay facade")
			await building.build_visuals_gradual(self, job)
		if gradual and slice_exhausted(): await _pause()
	FeatureBuilder.build_tile(self, world.details(key))
	await ForestScenery.build_trees(self, world.trees(key, grid), gradual)
	await ForestScenery.build_brush(self, planned.brush, gradual)
	await ScatterScenery.build_placements(self, planned.scatter, gradual)
	if gradual: await _pause()
	await _build_navigation(gradual)
	_stabilize_support_names(self)
	_measure_slice()

static func plan(world: OpenWorldField, cell: Vector2i) -> Dictionary:
	var bounds := world.tiles.rect(cell, world.profile)
	var owned := world.locations.spawns(cell, true)
	var result := _sample_ground(world, bounds, owned, true)
	var brush: Array[Transform3D] = []
	result.scatter = ScatterScenery.plan_tile(world, cell, result.grid, brush)
	result.brush = brush
	for neighbour in world.tiles.neighbours(cell): world.trees(neighbour)
	var spans: Array[Rect2] = []
	result.water = _river(result.grid, spans)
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
	result.roadside = OpenRoadside.plan(world, cell, result.grid)
	return result

func _seam_trees(neighbour: Vector2i) -> Array[Dictionary]:
	return (field as OpenWorldField).trees(neighbour)

func _append_water_obstacles(source: NavigationMeshSourceGeometryData3D) -> void:
	for deck in _decks: OpenCrossings.add_navigation(source, deck.road, deck.span)
	for span in _deep_spans:
		var a := span.position
		var b := span.end
		var outline := PackedVector3Array([Vector3(a.x, 0, a.y), Vector3(b.x, 0, a.y), Vector3(b.x, 0, b.y), Vector3(a.x, 0, b.y)])
		source.add_projected_obstruction(outline, OpenWorldField.RIVER_LEVEL - 8.0, 8.1, false)
	for pond: Dictionary in (field as OpenWorldField).details(key).get("ponds", []):
		source.add_projected_obstruction(WorldFeatures.pond_outline(pond, 0), pond.level - 8.0, 10.0, false)

## The terrain itself clips the waterline. Own only interior cells, but include
## the one-cell halo in both navigation layers' deep-water exclusion spans.
static func _river(lattice: TerrainGrid, spans: Array[Rect2]) -> Array:
	var level := OpenWorldField.RIVER_LEVEL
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
			var deep := lowest < level - OpenWorldField.FORD_DEPTH
			if deep and start < 0: start = i
			if start >= 0 and (not deep or i == stride - 2):
				var end := i + 1 if deep else i
				spans.append(Rect2(lattice.x0 + start * lattice.step_x, z - lattice.step_z,
					(end - start) * lattice.step_x, lattice.step_z))
				start = -1
			if lowest >= level or i == 0 or i == stride - 2 or j == 0 or j == lattice.rows - 2: continue
			wet = true
			for k in [a, b, b+1, a, b+1, a+1]:
				var x := lattice.x0 + (i if k == a or k == b else i + 1) * lattice.step_x
				st.set_normal(Vector3.UP)
				st.set_uv(Vector2(x * 0.04, clampf(level - h[k], 0, 0.5)))
				st.add_vertex(Vector3(x, level, z if k < b else z - lattice.step_z))
	return st.commit_to_arrays() if wet else []
