extends SceneTree
## Biome patches, the environment field and their readers (world generation
## stages 6–9), forest stands, tree records and checkpoint clearance.
var failures: Array[String] = []

func _init() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok and not message in failures: failures.append(message)

func run() -> void:
	_catalog()
	_environment()
	for seed_value in [42, 137]: _reproducible(seed_value)
	_bounded()
	_shares()
	_natives()
	_boundary()
	_readers()
	_deadwood()
	_woodlands()
	_lakes()
	_stands()
	_trees()
	_leaning_fall()
	_clearance()
	await _navigation()
	for failure in failures: push_error("FAIL: " + failure)
	if failures.is_empty(): print("PASS: biome patches, boundaries, environment field, readers and forest stands")
	quit(0 if failures.is_empty() else 1)

func _catalog() -> void:
	var list := BiomeCatalog.biomes()
	for kind in TerrainLandforms.KINDS.size():
		check(list[kind].native_landform == kind, "Catalog index %d is the native biome of %s" % [kind, TerrainLandforms.KINDS[kind]])
	var sand := BiomeCatalog.index_of(&"sand_deadwood")
	check(sand >= TerrainLandforms.KINDS.size() and list[sand].native_landform == -1, "Sand deadwood is an alternative biome")
	var hosts: Array[int] = []
	for kind in TerrainLandforms.KINDS.size():
		if sand in BiomeCatalog.alternatives(kind): hosts.append(kind)
	check(hosts == [0, 5], "Sand deadwood replaces only meadow and forest basin")
	check(not list[sand].opening, "Sand deadwood stays out of the opening region")
	for biome in list:
		check(biome.species.size() == biome.species_weights.size() and biome.species.size() == biome.health.size(), "%s has one weight and health split per species" % biome.id)
		for split in biome.health: check(split.size() == TerrainLandforms.KINDS.size(), "%s health splits name every state" % biome.id)

func _environment() -> void:
	var field := WorldField.new(42)
	var other := WorldField.new(42)
	var sum_ok := true
	var same := true
	var sand := 0.0
	for i in range(-60, 61):
		var p := Vector2(i * 173.0, i * -97.0)
		var a := field.environment.sample(p)
		var b := other.environment.sample(p)
		var total := 0.0
		for w in a.soil: total += w
		sum_ok = sum_ok and is_equal_approx(total, 1.0) and a.humidity >= 0.0 and a.humidity <= 1.0
		same = same and a.soil == b.soil and a.humidity == b.humidity and a.disturbance == b.disturbance
		sand = maxf(sand, a.soil[EnvironmentField.Soil.SAND])
	check(sum_ok, "Soil weights form a convex blend and humidity stays in range")
	check(same, "The environment field is a pure function of seed and position")
	check(sand > 0.3, "Dry ground reaches sandy soil")

## Patch choices and boundary weights do not depend on query order or cache state.
func _reproducible(seed_value: int) -> void:
	var points: Array[Vector2] = []
	for j in range(-12, 13):
		for i in range(-12, 13):
			points.append(Vector2(i * 233.0 - 41.0, j * -211.0 + 17.0))
	var forward := WorldField.new(seed_value)
	var backward := WorldField.new(seed_value)
	var evicted := WorldField.new(seed_value)
	var first: Array = []
	for p in points: first.append(forward.biomes.at(p))
	var reversed: Array = []
	for index in range(points.size() - 1, -1, -1): reversed.push_front(backward.biomes.at(points[index]))
	# Fill both caches past their limits, then query again.
	for i in BiomeMap.CACHE_LIMIT + 40: evicted.biomes.choices(Vector2i(4000 + i, -3000))
	var mismatch := 0
	for index in points.size():
		var again := evicted.biomes.at(points[index])
		for other: BiomeMap.BiomeBlend in [reversed[index], again]:
			if other.ids != first[index].ids or other.weights != first[index].weights: mismatch += 1
	check(mismatch == 0, "Seed %d boundaries reproduce in reverse order and after cache eviction" % seed_value)
	var profile := WorldProfile.new()
	profile.region_size += 300
	var resized := WorldField.new(seed_value, profile)
	var moved := 0
	for p in points:
		if maxf(absf(p.x), absf(p.y)) < 1000.0: continue
		var a := forward.biomes.at(p)
		var b := resized.biomes.at(p)
		if a.ids != b.ids or a.weights != b.weights: moved += 1
	check(moved == 0, "Seed %d biome patches do not move with the access grid" % seed_value)

## One cold patch reads its neighbours' choices only through three parity levels.
func _bounded() -> void:
	for level_cell: Vector2i in [Vector2i(1, 1), Vector2i(-7, 3), Vector2i(10, -4)]:
		var map := WorldField.new(42).biomes
		map.choices(level_cell)
		check(map._choices.size() <= 25, "A patch at %s resolves within a bounded neighbourhood (%d)" % [level_cell, map._choices.size()])
	var map := WorldField.new(42).biomes
	for cell: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
		check(BiomeMap.parity(cell) == cell.x + 2 * cell.y, "Parity classes cover one 2 x 2 block")
	for y in range(-6, 7):
		for x in range(-6, 7):
			var cell := Vector2i(x, y)
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					if dx == 0 and dy == 0: continue
					check(BiomeMap.parity(cell + Vector2i(dx, dy)) != BiomeMap.parity(cell), "Touching patches never share a parity class")
	check(map.choices(Vector2i.ZERO).size() == TerrainLandforms.KINDS.size(), "A patch chooses for every landform")

func _shares() -> void:
	var sand := BiomeCatalog.index_of(&"sand_deadwood")
	var hits := 0
	var total := 0
	var repeats := 0
	var pairs := 0
	for seed_value in [42, 137, 7, 2024]:
		var map := WorldField.new(seed_value).biomes
		for y in range(-14, 15):
			for x in range(-14, 15):
				var cell := Vector2i(x, y)
				var choice := map.choices(cell)
				if map.site(cell).length() <= BiomeMap.OPENING_CLEAR:
					for kind in choice.size(): check(choice[kind] == kind, "Opening patches stay native")
					continue
				for kind in [0, 5]:
					total += 1
					if choice[kind] == sand: hits += 1
				for kind in [2, 4]: check(choice[kind] == kind, "Wetland and canyon keep their native biome")
				var right := map.choices(cell + Vector2i.RIGHT)
				pairs += 1
				if right[5] == sand and choice[5] == sand: repeats += 1
	var share := float(hits) / total
	print("BIOME_SHARE sand=%.3f sand_pairs=%.3f" % [share, float(repeats) / pairs])
	check(share > 0.15 and share < 0.27, "Sand deadwood covers about a fifth of meadow and basin patches (%.3f)" % share)
	check(float(repeats) / pairs < share * share * 1.2, "Neighbouring patches rarely repeat the alternative")
	var field := WorldField.new(42)
	var half := field.profile.region_size * 0.5
	var leaked := 0.0
	for j in range(-20, 21):
		for i in range(-20, 21):
			var p := Vector2(i, j) * (half - BiomeMap.OPENING_FADE) / 20.0
			var blend := field.biomes.at(p)
			for id in blend.ids:
				if not BiomeCatalog.biomes()[id].opening: leaked = maxf(leaked, blend.total(id))
	check(leaked == 0.0, "No alternative forest or sand inside the opening region")

## Without a substituted patch a native reproduces its landform's former tables.
func _natives() -> void:
	var field := WorldField.new(42)
	var compared := 0
	for i in range(-500, 501):
		var p := Vector2(i * 61.0, i * 37.0 - 900.0)
		var mix := field.regions.blend(p)
		var biome := field.biomes.at(p, mix)
		var native := true
		for id in biome.ids:
			if BiomeCatalog.biomes()[id].native_landform < 0: native = false
		if not native: continue
		compared += 1
		check(is_equal_approx(biome.amount(&"moisture"), mix.amount(TerrainLandforms.MOISTURE)), "Native biomes carry landform moisture")
		check(is_equal_approx(biome.amount(&"rock"), mix.amount(TerrainLandforms.ROCK_EXPOSURE)), "Native biomes carry landform rock exposure")
		for roll in [0.03, 0.31, 0.58, 0.97]:
			check(biome.pick(roll) == mix.pick(roll), "Native biome rolls follow the landform rolls")
	check(compared > 300, "Enough native samples to compare")

## Both sides of a boundary read the same weights; the blend band stays narrow.
func _boundary() -> void:
	var field := WorldField.new(42)
	var sand := BiomeCatalog.index_of(&"sand_deadwood")
	var found := 0
	var widths: Array[float] = []
	for j in range(-60, 61):
		for i in range(-60, 61):
			var p := Vector2(i * 47.0, j * 47.0)
			var share := field.biomes.at(p).total(sand)
			if share > 0.05 and share < 0.95: found += 1
			var patches: Dictionary = field.biomes.patches(p)
			if patches.cells.size() != 2 or widths.size() >= 12: continue
			var cell: Vector2i = patches.cells[0]
			var weight := func(q: Vector2) -> float:
				var near: Dictionary = field.biomes.patches(q)
				var index: int = near.cells.find(cell)
				return 0.0 if index < 0 else near.weights[index]
			var step := Vector2(weight.call(p + Vector2.RIGHT) - weight.call(p + Vector2.LEFT), weight.call(p + Vector2.DOWN) - weight.call(p + Vector2.UP))
			if step.length() < 0.0001: continue
			step = step.normalized()
			var low := p
			var high := p
			while weight.call(low) > 0.0 and low.distance_to(p) < 400.0: low -= step
			while weight.call(high) < 1.0 and high.distance_to(p) < 400.0: high += step
			widths.append(low.distance_to(high))
	check(found > 0, "Seed 42 has a sand deadwood boundary near the opening")
	check(widths.size() >= 12, "Enough patch boundaries sampled")
	for width in widths:
		check(width < BiomeMap.BLEND * 2.0 * 2.5, "A boundary blends within a narrow band (%.1f m)" % width)
	# Continuous: weights change by little over half a metre anywhere.
	var jump := 0.0
	for i in range(-400, 401):
		var p := Vector2(i * 9.7, 1830.0 - i * 4.1)
		jump = maxf(jump, absf(field.biomes.at(p).total(sand) - field.biomes.at(p + Vector2(0.5, 0)).total(sand)))
	check(jump < 0.05, "Boundary weights are continuous (%.3f per 0.5 m)" % jump)

## Ground colour, shader weights, scatter and features read the biome blend.
func _readers() -> void:
	var field := WorldField.new(42)
	var sand := BiomeCatalog.index_of(&"sand_deadwood")
	var inside := Vector2.INF
	for j in range(-80, 81):
		for i in range(-80, 81):
			var p := Vector2(i * 53.0, j * 53.0)
			if field.biomes.at(p).total(sand) == 1.0 and not is_finite(field.terrain(p).water_height):
				inside = p
				break
		if inside.is_finite(): break
	check(inside.is_finite(), "Seed 42 has pure sand deadwood ground")
	if not inside.is_finite(): return
	var sample := field.surface(inside.x, inside.y)
	var weights := field.surface_weights(sample)
	check(is_equal_approx(weights.y, BiomeCatalog.biomes()[sand].moisture), "Sand ground reports its own dampness to the shader")
	var tint := field.ground_tint(inside, sample, 0.0)
	var bare := sample.duplicate()
	bare.erase("biome")
	check(tint.is_equal_approx(field.ground_tint(inside, bare, 0.0)), "A sample without a cached biome paints the same ground colour")
	var paint := field.soil_at(inside, sample.biome).paint
	check(paint.a > 0.5 and tint.r > tint.b * 1.12, "Sand deadwood paints pale sandy ground")
	var key := field.tiles.at(Vector3(inside.x, 0, inside.y), field.profile)
	var plan := ChunkGenerator.plan(field, key)
	var grass := 0
	var drift := 0
	for layer: StringName in plan.scatter:
		for item: Dictionary in plan.scatter[layer]:
			var at := Vector2(item.pose.origin.x, item.pose.origin.z)
			if field.biomes.at(at).total(sand) < 1.0: continue
			if layer in [&"grass", &"fern", &"tall_grass", &"reed"]: grass += 1
			if layer in [&"drift_log", &"dry_tuft", &"sand_mound"]: drift += 1
	check(grass == 0, "Sand deadwood grows no ordinary grass, fern or reed")
	check(drift > 0, "Sand deadwood grows its own scatter")

func _deadwood() -> void:
	var field := WorldField.new(42)
	var sand := BiomeCatalog.index_of(&"sand_deadwood")
	var native := BiomeMap.BiomeBlend.single(BiomeCatalog.index_of(&"mixed_forest"))
	var dry := BiomeMap.BiomeBlend.single(sand)
	check(WorldWind.exposure_for(dry) > WorldWind.exposure_for(native), "Bare trunks leave more side wind than a leafy forest")
	check(WorldWind.dryness_for(dry) > WorldWind.dryness_for(native), "Dry forest lifts more dust")
	check(dry.amount(&"dry_haze") > native.amount(&"dry_haze"), "Fog is tinted in deadwood")
	# This seed's old deadwood fixture now lies beside the opening station.
	var protected := SlenderSpeakerSpawns.plan(field, Vector2i(3, -5))
	var tile_center := field.tiles.rect(protected.tile, field.profile).get_center()
	check(tile_center.distance_to(RelayDirectory.opening_point(field)) < SlenderSpeakerSpawns.SAFE_RADIUS
		and protected.candidates.is_empty(), "The opening protects nearby deadwood from giants")
	var plan := SlenderSpeakerSpawns.plan(field, Vector2i(7, 5))
	var found := false
	for point: Vector3 in plan.candidates:
		var p := Vector2(point.x, point.z)
		var biome := field.biome_at(p)
		if biome.total(sand) < 0.85 or not SlenderSpeakerSpawns.forest_valid(field, point): continue
		found = true
		check(SlenderSpeakerSpawns.static_valid(field, point), "Deadwood with standing trunks is giant habitat")
		var entry := BiomeCatalog.biomes()[sand]
		var allowed := entry.speaker_habitat
		entry.speaker_habitat = false
		var excluded := not SlenderSpeakerSpawns.static_valid(field, point)
		entry.speaker_habitat = allowed
		check(excluded, "The habitat flag can exclude an otherwise valid encounter")
		var key := field.tiles.at(point, field.profile)
		var tile := ChunkGenerator.plan(field, key)
		var channels: PackedByteArray = tile.arrays[Mesh.ARRAY_CUSTOM2]
		var vertices: PackedVector3Array = tile.arrays[Mesh.ARRAY_VERTEX]
		check(channels.size() == 4 * vertices.size(), "Every mesh vertex carries four packed soil weights")
		var heard := false
		var bare := false
		for i in range(0, vertices.size(), 23):
			var v := vertices[i]
			var at := Vector2(v.x, v.z)
			var mix := field.biome_at(at)
			var soil := field.soil_at(at, mix)
			var sum := 0.0
			for w in soil.soil: sum += w
			check(is_equal_approx(sum, 1.0), "Blended soil stays normalised")
			if is_finite(field.terrain(at).water_height): continue
			for j in 4:
				check(absf(channels[i * 4 + j] / 255.0 - soil.soil[j + 1]) <= 1.01 / 255.0, "Shader weights match the field")
			if mix.total(sand) < 0.999: continue
			if FootstepSurface.ground(field, v) == FootstepSurface.Kind.SAND: heard = true
			var cover := WorldAmbience.forest_at(field, v)
			if cover.y == 0.0 and cover.z > 0.0:
				bare = true
				check(WorldWindAudio.rush_rate(WorldWind.GALE, cover.y, 1.0) == 0.0, "No leaf rush in deadwood")
				check(WorldAmbience.weights(1.0, cover.x, 0.0, cover.z).tree_creak > cover.x, "More creaks among dead trunks")
		check(heard and bare, "Sand footfalls and bare stands occur on the encounter tile")
		check(tile.scatter.sand_mound.any(func(item): return item.get("root", false)), "Sand collects around trunks")
		break
	check(found, "Seed 42 has an eligible deadwood encounter")

const BOOKMARKS = preload("res://tests/playgrounds/grid_streaming_playground.gd").BOOKMARKS
const SURVEY = preload("res://world/terrain/terrain_survey.gd")

func _woodlands() -> void:
	var field := WorldField.new(42)
	var locations := {"Burnt forest": &"burnt_forest", "Plantation": &"plantation",
		"Dense conifers": &"dense_conifers", "Birch grove": &"birch_grove"}
	for label in locations:
		var p: Vector2 = BOOKMARKS[label]
		var mix := field.biome_at(p)
		var entry := BiomeCatalog.biomes()[mix.dominant()]
		check(entry.woodland and entry.id == locations[label] and entry.speaker_habitat, "%s landmark selects the expected woodland and habitat" % label)
		var trees := field.trees(field.tiles.at(Vector3(p.x, 0, p.y), field.profile))
		var matched := 0
		var charred := 0
		for tree in trees:
			var at := Vector2(tree.point.x, tree.point.z)
			if field.biome_at(at).total(mix.dominant()) < 0.999: continue
			matched += 1
			if tree.health == TreeSpecies.Health.BURNT: charred += 1
			check(BiomeCatalog.kind_species(tree.mesh_kind) in entry.species, "Only the configured species grow inside %s" % label)
			if entry.row_alignment > 0.0:
				var row: float = (tree.lattice.x + 0.5) * ForestStands.LATTICE
				check(absf(at.x - row) < ForestStands.LATTICE * 0.1, "Plantation rows stay aligned")
		check(matched > 3, "%s includes a stand of trees" % label)
		if entry.ash_cover > 0.0:
			var soil := field.soil_at(p, mix)
			check(soil.soil[EnvironmentField.Soil.ASH] > 0.5 and charred > matched / 2, "Ash and charred trunks dominate the burn")
	var pine := field.biome_at(BOOKMARKS["Dense conifers"])
	var birch := field.biome_at(BOOKMARKS["Birch grove"])
	check(WorldWind.exposure_for(pine) < WorldWind.exposure_for(birch), "Pines give more shelter than the open grove")

func _lakes() -> void:
	var field := WorldField.new(42)
	check(field.lakes.at(field, Vector2.ZERO) == null, "The opening never owns a lake")
	var lake := field.lakes.at(field, BOOKMARKS.Lake)
	check(lake != null, "The lake bookmark reaches a lake region")
	if lake == null: return
	var p := lake.center
	var ground := field.surface(p.x, p.y)
	check(lake.shore(BOOKMARKS.Lake) > 0.0 and lake.shore(BOOKMARKS.Lake) < RegionalLakes.BANK, "The RV starts on the lake bank")
	check(ground.reserved and ground.occupied and ground.water_height == lake.level and ground.height < lake.level - WorldField.FORD_DEPTH, "The lake centre is reserved deep water")
	var observed := SURVEY.sample(field, Vector2i((p / SURVEY.STEP).round()))
	check(observed.y == SURVEY.Cover.WATER and is_equal_approx(observed.x, lake.level), "Survey records the water surface")
	check(not field.locations.near_road(p, lake.reach + OpenRoad.FADE), "No road shoulder crosses the lake")
	for site in field.locations.plan(field.regions.at(p)):
		check(site.distance_to(p) >= lake.reach + SitePlan.FADE, "Lake avoids the graded lot")
	var key := field.tiles.at(Vector3(p.x, 0, p.y), field.profile)
	var rect := field.tiles.rect(key, field.profile)
	var side := Vector2i.RIGHT if p.x > rect.get_center().x else Vector2i.LEFT
	var fresh := WorldField.new(42)
	var other := ChunkGenerator.plan(fresh, key + side)
	var own := ChunkGenerator.plan(field, key)
	for plan in [own, other]:
		check(not plan.deep.is_empty() and not plan.water.is_empty(), "Both tiles emit water and deep navigation exclusions")
		if plan.water.is_empty(): continue
		for flag: Vector2 in plan.water[Mesh.ARRAY_TEX_UV2]:
			check(flag.x == 1.0, "Lake triangles select wind ripples across the seam")
		for vertex: Vector3 in plan.water[Mesh.ARRAY_VERTEX]:
			check(is_equal_approx(vertex.y, lake.level), "One flat lake surface crosses the tile seam")
		for span: AABB in plan.deep:
			check(span.position.y < lake.level and span.end.y > lake.level, "Navigation obstruction follows the local waterline")
	var a: TerrainGrid = own.grid
	var b: TerrainGrid = other.grid
	var wet := 0
	for j in a.rows:
		var i := j * a.columns + (a.columns - 2 if side.x > 0 else 1)
		var k := j * b.columns + (1 if side.x > 0 else b.columns - 2)
		if a.flags[i] & TerrainGrid.WET: wet += 1
		check(a.heights[i] == b.heights[k] and a.flags[i] == b.flags[k], "Lake and shore match across independently planned tiles")
	check(wet > 0, "The tested seam crosses open water")
	for i in RegionalLakes.LIMIT + 1:
		field.lakes.at(field, field.regions.center(Vector2i(2000 + i, -1000)))
	var rebuilt := field.lakes.at(field, p)
	check(rebuilt != null and rebuilt != lake and rebuilt.center == p and rebuilt.shore(BOOKMARKS.Lake) == lake.shore(BOOKMARKS.Lake), "Lake geometry survives eviction")
	check(field.lakes._plans.size() <= RegionalLakes.LIMIT, "Lake cache stays bounded")

## Reproduce thin detail triangles on dirt tiles, in the giant layer on the
## first three and the regular layer on the fourth, and test both navigation
## maps on a last tile with a deep lake and a walkable bank.
func _navigation() -> void:
	var host := preload("res://tests/support/terrain_host.gd").new()
	root.add_child(host)
	NavigationServer3D.map_set_merge_rasterizer_cell_scale(host.get_world_3d().navigation_map, 0.025)
	var field := WorldField.new(42)
	var lake := field.lakes.at(field, BOOKMARKS.Lake)
	if lake != null:
		var center := Vector3(lake.center.x, lake.level, lake.center.y)
		var shore := field.tiles.at(center, field.profile)
		for key: Vector2i in [Vector2i(3, 22), Vector2i(-22, 8), Vector2i(-3, 0), Vector2i(7, -15), shore]:
			var chunk := ChunkGenerator.new()
			chunk.key = key
			chunk.set_meta("skip_actors", true)
			host.add_child(chunk)
			await chunk.generate(field, POISpawner.new(), true)
			var ready := await preload("res://tests/support/test_wait.gd").navigation_ready(self, [chunk])
			check(ready, "Both navigation bakes finish at %s" % key)
			if not ready: continue
			for region: NavigationRegion3D in [chunk.navigation, chunk.giant_navigation]:
				var mesh := region.navigation_mesh
				check(mesh.get_polygon_count() > 0, "%s keeps its polygons at %s" % [region.name, key])
				var edges := {}
				for i in mesh.get_polygon_count():
					var face := mesh.get_polygon(i)
					for j in face.size():
						var edge := Vector2i(mini(face[j], face[j-1]), maxi(face[j], face[j-1]))
						edges[edge] = edges.get(edge, 0) + 1
						check(edges[edge] <= 2, "No %s edge has three owners at %s" % [region.name, key])
			if key == shore:
				var bank := Vector3(BOOKMARKS.Lake.x, field.height_at(BOOKMARKS.Lake.x, BOOKMARKS.Lake.y), BOOKMARKS.Lake.y)
				for map: RID in [host.get_world_3d().navigation_map, host.giant_navigation_map]:
					check(NavigationServer3D.map_get_closest_point(map, center).distance_to(center) > lake.radius * 0.4, "Deep lake bed excludes navigation")
					check(NavigationServer3D.map_get_closest_point(map, bank).distance_to(bank) < 3.0, "Lake bank is navigable")
	host.queue_free()
	await process_frame

## Compact identity of a planned tile, for order and reproducibility checks.
static func _signature(trees: Array[Dictionary]) -> Array:
	var result := []
	for tree in trees: result.append([tree.point, tree.mesh_kind, tree.pose, tree.color])
	return result

func _stands() -> void:
	var key := Vector2i(-7, -2)
	var neighbours := ChunkLayout.new().neighbours(key)
	var forward := WorldField.new(42)
	var own := _signature(forward.trees(key))
	for next in neighbours: forward.trees(next)
	var backward := WorldField.new(42)
	var later := []
	for i in range(neighbours.size() - 1, -1, -1): later.append(_signature(backward.trees(neighbours[i])))
	check(_signature(backward.trees(key)) == own, "A tile plans the same trees whether its neighbours load before or after it")
	later.reverse()
	for i in neighbours.size():
		check(later[i] == _signature(forward.trees(neighbours[i])), "Neighbour %s plans the same trees in either load order" % neighbours[i])
	check(own.size() > 20, "The mixed-forest test tile holds a forest")
	# Children of a lattice cell in another tile belong to the tile they root in.
	var rect := forward.tiles.rect(key, forward.profile)
	var crossing := 0
	var seen := {}
	var duplicates := 0
	for cell in [key] + neighbours:
		for tree in forward.trees(cell):
			if seen.has(tree.point): duplicates += 1
			seen[tree.point] = true
			check(forward.tiles.at(tree.point, forward.profile) == cell, "Every tree belongs to the tile of its root")
			if cell == key and not rect.has_point((Vector2(tree.lattice) + Vector2(0.5, 0.5)) * ForestStands.LATTICE): crossing += 1
	check(crossing > 0, "Some trees in a tile grow from parent cells in a neighbouring tile")
	check(duplicates == 0, "No tree is planned by two tiles")
	# Plans never read the destruction ledger; builders apply it.
	var ledgered := WorldField.new(42)
	ledgered.destroyed_trees[TreeImpact.forest_id(key, 0)] = true
	check(_signature(ledgered.trees(key)) == own, "The destruction ledger does not shift tree indices")
	forward.forest_cache.clear()
	check(_signature(forward.trees(key)) == own, "A tile replans identically after its cache is dropped")
	for biome in BiomeCatalog.biomes():
		check(BiomeCatalog.meshes(biome).size() <= BiomeCatalog.MAX_MESHES, "%s draws at most %d tree meshes" % [biome.id, BiomeCatalog.MAX_MESHES])

func _trees() -> void:
	var field := WorldField.new(42)
	var kinds := {}
	var leaning := 0
	var floating := 0
	var hanging := 0
	var root_ends: Dictionary[int, PackedVector3Array] = {}
	var radii := []
	var sunk_too_far := 0
	for key: Vector2i in [Vector2i(-7, -2), Vector2i(3, 2), Vector2i(10, -3), Vector2i(6, 6)]:
		for tree in field.trees(key):
			kinds[tree.mesh_kind] = true
			var trunk: Transform3D = tree.trunk
			var axis := trunk.basis.y.normalized()
			if axis.angle_to(Vector3.UP) > deg_to_rad(1.0): leaning += 1
			check(trunk.origin.is_equal_approx(tree.point + trunk.basis.y * 0.5), "A trunk box stands on its tree's root")
			check(is_equal_approx(trunk.basis.x.length(), tree.radius * 2.0), "A trunk box is as thick as the bole")
			radii.append(tree.radius)
			# A-10: the root meets the terrain triangle and no buttress ends above
			# the ground, also where it reaches over the next triangle.
			var grid := field._tree_grid(Vector2(tree.point.x, tree.point.z))
			grid.probe(tree.point.x, tree.point.z)
			var ground := grid.height
			var normal := grid.normal
			if tree.point.y > ground + 0.001: floating += 1
			var downhill := Vector2(normal.x, normal.z)
			if downhill.length() > 0.05 and tree.health != TreeSpecies.Health.HALF_BURIED:
				if ground - tree.point.y > 1.5: sunk_too_far += 1
			if not root_ends.has(tree.mesh_kind): root_ends[tree.mesh_kind] = _root_ends(ForestMeshes.tree(tree.mesh_kind))
			for vertex in root_ends[tree.mesh_kind]:
				var end: Vector3 = tree.pose * vertex
				var end_grid := field._tree_grid(Vector2(end.x, end.z))
				if end_grid.probe(end.x, end.z) and end.y > end_grid.height: hanging += 1
	check(floating == 0, "Tree roots meet the terrain triangles (A-10)")
	check(hanging == 0, "Every buttress ends in the ground (%d root vertices hang above it)" % hanging)
	check(sunk_too_far == 0, "Slope sinking stays shallow")
	check(leaning > 0, "Some trees lean slightly")
	check(radii.max() > radii.min() * 1.25, "Trunk collision follows bole thickness rather than a fixed column")
	check(kinds.size() >= 4, "Several species, variants and health states appear")
	# Sand deadwood: dead, snapped and half-buried trees, no living canopy.
	var sand := BiomeCatalog.index_of(&"sand_deadwood")
	var states := {}
	var found := 0
	for x in range(-30, 30):
		for z in range(-30, 30):
			if found > 120: break
			var key := Vector2i(x, z)
			var centre := field.tiles.rect(key, field.profile).get_center()
			if field.biomes.at(centre).total(sand) < 0.999: continue
			for tree in field.trees(key):
				if field.biomes.at(Vector2(tree.point.x, tree.point.z)).total(sand) < 0.999: continue
				states[tree.health] = true
				found += 1
	check(found > 10, "Sand deadwood grows trees")
	check(not states.has(TreeSpecies.Health.LIVING), "Sand deadwood has no living canopy")
	check(states.has(TreeSpecies.Health.DEAD) and states.size() >= 3, "Sand deadwood mixes dead, snapped and half-buried trees")

## The end rings of the buttresses: the lowest wood of a close tree mesh.
static func _root_ends(mesh: ArrayMesh) -> PackedVector3Array:
	var lowest := mesh.get_aabb().position.y
	var ends := {}
	for vertex: Vector3 in mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		if vertex.y < lowest * 0.5: ends[vertex] = true
	return PackedVector3Array(ends.keys())

func _leaning_fall() -> void:
	var field := WorldField.new(42)
	var tested := {}
	for candidate in field.trees(Vector2i(-6, 4)):
		if candidate.health != TreeSpecies.Health.HALF_BURIED: continue
		var species := BiomeCatalog.kind_species(candidate.mesh_kind)
		var cut_height: float = candidate.bury + TreeFall.BREAK_HEIGHT
		var above_fork: bool = cut_height > candidate.pose.basis.y.y * species.fork
		if tested.has(above_fork) or candidate.trunk.basis.y.y - cut_height <= TreeFall.MAX_LOG_LENGTH: continue
		_check_logs(candidate)
		tested[above_fork] = true
	check(tested.size() == 2, "Seed 42 has half-buried trees that break both above and below the fork")

func _check_logs(tree: Dictionary) -> void:
	var host := Node3D.new()
	root.add_child(host)
	var trunks := ForestTrunks.new()
	host.add_child(trunks)
	trunks.add_trunk(tree)
	var mesh := ForestMeshes.tree(tree.mesh_kind)
	trunks.visuals = ForestScenery.batch(host, "ForestTree%d" % tree.mesh_kind, mesh, [tree.pose])
	# Inspect the real break before physics moves the separate bodies.
	trunks._break_tree(trunks.get_child(0), Vector3.FORWARD, Vector3.INF)
	var fall: TreeFall = host.get_node("TreeDebris").get_child(0)
	var up: Vector3 = tree.trunk.basis.y.normalized()
	var path: PackedVector3Array = mesh.get_meta("trunk_leader")
	var start := fall.stump.global_position
	check(absf(start.y - tree.point.y - tree.bury - TreeFall.BREAK_HEIGHT) < 0.001 and fall.stump.global_basis.y.is_equal_approx(up),
		"The stump follows the buried trunk up to the break height above ground")
	check(fall.wood_bodies.size() > 1, "The leaning tree produces multiple logs")
	for body in fall.wood_bodies:
		var shape: CollisionShape3D = body.find_children("*", "CollisionShape3D", false, false)[0]
		var half: Vector3 = shape.global_basis.y * shape.shape.height * 0.5
		var end := shape.global_position + half
		check((shape.global_position - half).distance_to(start) < 0.001, "Each collider starts at the previous cut")
		check(body.center_of_mass.is_equal_approx(shape.position) and shape.shape.height <= TreeFall.MAX_LOG_LENGTH + 0.001,
			"Each log keeps a centred, bounded collider")
		for point: Vector3 in [start, end]:
			var local: Vector3 = tree.pose.affine_inverse() * point
			var expected := Vector3.UP * local.y
			if local.y > path[0].y:
				expected = path[0].lerp(path[1], inverse_lerp(path[0].y, path[1].y, local.y))
			check(point.distance_to(tree.pose * expected) < 0.001, "Log ends follow the rendered trunk through its bend")
		var bottom := INF
		var top := -INF
		for child in body.get_children():
			if not child is MeshInstance3D or not child.mesh is ArrayMesh: continue
			for vertex: Vector3 in child.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
				var height := up.dot(child.to_global(vertex) - start)
				bottom = minf(bottom, height)
				top = maxf(top, height)
		check(absf(bottom) < 0.001 and absf(top - up.dot(end - start)) < 0.001, "The wood is cut at the two ends of its collider")
		start = end
	host.free()

func _clearance() -> void:
	var field := WorldField.new(42)
	var key := Vector2i(-7, -2)
	var trees := field.trees(key)
	var target: Dictionary = trees[trees.size() / 2]
	var root: Vector3 = target.point
	var ledger := {}
	var player := Transform3D(Basis.IDENTITY, root + Vector3(0.3, 0.2, 0.0)).translated_local(ForestStands.PLAYER_CENTRE)
	var added := ForestStands.clear_under(field, ledger, [[player, ForestStands.PLAYER_EXTENTS]])
	var id := TreeImpact.forest_id(key, trees.size() / 2)
	check(ledger.has(id) and id in added, "A player restored on a tree spot clears that tree")
	var far := Transform3D(Basis.IDENTITY, root + Vector3(40, 0, 40))
	var before := ledger.size()
	var vehicle := far.translated_local(ForestStands.VEHICLE_CENTRE)
	ForestStands.clear_under(field, ledger, [[vehicle, ForestStands.VEHICLE_EXTENTS]])
	for cell in field.tiles.covering(AABB(far.origin - Vector3(16, 0, 16), Vector3(32, 1, 32)), field.profile):
		var planned := field.trees(cell)
		for i in planned.size():
			if ForestStands.trunk_overlaps(planned[i], vehicle, ForestStands.VEHICLE_EXTENTS):
				check(ledger.has(TreeImpact.forest_id(cell, i)), "Every trunk under a parked vehicle is cleared, in any tile")
	check(ledger.size() >= before, "Clearing only adds records")
	var upright := ForestStands.simple(Vector3.ZERO, 12.0)
	check(ForestStands.trunk_overlaps(upright, Transform3D(Basis.IDENTITY, Vector3(0.0, 11.0, 0.0)), Vector3(0.3, 0.3, 0.3)), "A box at the top of a trunk overlaps it")
	check(not ForestStands.trunk_overlaps(upright, Transform3D(Basis.IDENTITY, Vector3(0.0, 13.0, 0.0)), Vector3(0.3, 0.3, 0.3)), "A box above a trunk does not overlap it")
	check(not ForestStands.trunk_overlaps(upright, Transform3D(Basis.IDENTITY, Vector3(2.0, 5.0, 0.0)), Vector3(0.5, 3.0, 0.5)), "A box beside a trunk does not overlap it")
