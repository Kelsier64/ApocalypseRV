extends WorldField
class_name OpenWorldField
## The preview has no road axis, mileage or scheduled stops. Surface queries
## depend only on seed and world XZ, including across negative coordinates.
const RIVER_LEVEL := -5.0
const FORD_DEPTH := 0.38
const NO_ROAD := {"distance": 1.0e8, "width": 0.0}
var regions: RegionPlanner
var locations: SitePlanner
var tiles := ChunkLayout.new()
var opening: Dictionary
var drainage := FastNoiseLite.new()
var discharge := FastNoiseLite.new()
var faults := FastNoiseLite.new()
var swells := FastNoiseLite.new()
var erosion := FastNoiseLite.new()
var wear := FastNoiseLite.new()
var soil := FastNoiseLite.new()
var groves := FastNoiseLite.new()
var _details: Dictionary[Vector2i, Dictionary] = {}

func _init(value: int = 42, settings: OpenWorldProfile = null) -> void:
	super(value, settings if settings != null else OpenWorldProfile.new())
	tiles.square = true
	regions = RegionPlanner.new(value, profile)
	var noises := [macro, medium, detail, clusters, drainage, discharge, faults]
	var scales := [0.00088, 0.0038, 0.034, 0.019, 0.00052, 0.00078, 0.0019]
	for index in noises.size():
		var noise: FastNoiseLite = noises[index]
		noise.seed = regions.rng(Vector2i.ZERO, "noise_%d" % index).randi()
		noise.frequency = scales[index]
		noise.fractal_octaves = 2 if index != 4 else 1
		noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	# Keep the old noise seeds intact. Single-octave swells form smooth
	# shoulders, while broad woodland gaps survive across tile boundaries.
	swells.seed = regions.rng(Vector2i.ZERO, "swells").randi()
	swells.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	swells.frequency = 0.008
	swells.fractal_octaves = 1
	groves.seed = regions.rng(Vector2i.ZERO, "groves").randi()
	groves.frequency = 0.006
	groves.fractal_octaves = 2
	erosion.seed = regions.rng(Vector2i.ZERO, "erosion").randi()
	erosion.frequency = 0.009
	erosion.fractal_octaves = 1
	erosion.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	wear.seed = regions.rng(Vector2i.ZERO, "ruts").randi()
	wear.frequency = 0.098
	wear.fractal_octaves = 2
	soil.seed = regions.rng(Vector2i.ZERO, "country_5").randi()
	soil.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	soil.frequency = 0.0045
	soil.fractal_octaves = 2
	# Use the authored shelter apron as the exit, facing north. Its building
	# root is at exactly (0, 0, 0), so four chunks share the same foundation.
	var frame := Transform3D(Basis(Vector3.BACK, Vector3.UP, Vector3.LEFT), Vector3.FORWARD * 49.0)
	opening = {"index": 0, "id": "opening", "s": 0.0, "road": frame, "side": 1.0,
		"seed": regions.rng(Vector2i.ZERO, "opening").randi(), "placement": "roadside"}
	WalkInSites.configure(opening, profile.opening_shelter_id())
	opening.plan = SitePlan.new(value, opening.id, POIConfig.definition_for_site(opening),
		PoiDefinition.Access.FIXED, Vector2.ZERO, Vector2.UP, 0.0)
	locations = SitePlanner.new(self)

func sites_at_tile(key: Vector2i) -> Array[Dictionary]:
	return locations.spawns(key)

func scanner_field() -> WorldField:
	return OpenWorldField.new(world_seed, profile.duplicate(true))

func stop(index: int) -> Dictionary:
	return opening if index == 0 else {}

func sites_near_z(z: float, radius: float = 240.0) -> Array[Dictionary]:
	var sites: Array[Dictionary] = []
	if absf(z) <= radius + RegionPlanner.OPENING_RADIUS: sites.append(opening)
	return sites

func road_query(x: float, z: float) -> Dictionary:
	return locations.nearest(Vector2(x, z))

## Continuous bearing strength shared by tyre contacts and both mesh densities.
## The river cuts below the ordinary terrain floor. Away from its banks, only
## low, humid pockets collect enough water to turn loose soil into deep mud.
func softness(p: Vector2, height: float, road: Dictionary, contact: OpenRoad.Contact) -> float:
	if contact in [OpenRoad.Contact.ASPHALT, OpenRoad.Contact.GRAVEL]: return 0.0
	var low := 1.0 - smoothstep(0.0, 9.0, height)
	var bank := 1.0 - smoothstep(RIVER_LEVEL + 0.8, RIVER_LEVEL + 3.6, height)
	var wet := regions.moisture(p) + soil.get_noise_2dv(p) * 0.2
	var patch := detail.get_noise_2dv(p)
	var loose := smoothstep(0.12, 0.55, wet + 0.18 * low + 0.26 * patch)
	var mud := low * smoothstep(0.30, 0.59, wet + 0.24 * patch)
	var amount := maxf(0.5 * loose + 0.5 * mud, bank)
	if amount <= 0.0: return 0.0
	var clearance := regions.plan(regions.at(p)).clearance(p)
	amount *= smoothstep(8.0, 21.0, clearance)
	# Packed tracks drain better. Keep junctions, crossings and their
	# approaches firm using the same margin as the ruts.
	if contact == OpenRoad.Contact.DIRT:
		amount *= 0.72 * road.get("wear", 0.0)
	return amount

func track_data(p: Vector2, sample: Dictionary) -> Color:
	var contact := OpenRoad.contact(sample.road, sample.height)
	return Color(sample.road.get("rut", 0.0), softness(p, sample.height, sample.road, contact), 0)

func surface_weights(sample: Dictionary) -> Vector2:
	var mix: RegionPlanner.Blend = sample.mix
	return Vector2(mix.amount(TerrainLandforms.ROCK_EXPOSURE), mix.amount(TerrainLandforms.MOISTURE))

## Slope is rise over run from the same height stencil as the mesh normal.
## Unwarped climate lets a wet valley extend through different landforms.
func ground_tint(p: Vector2, sample: Dictionary, slope: float) -> Color:
	var mix: RegionPlanner.Blend = sample.mix
	var grain := soil.get_noise_2dv(p)
	var bank := (1.0 - smoothstep(12.0, 113.0, sample.valley)) * (1.0 - smoothstep(-3.0, 6.0, sample.height))
	var wet := smoothstep(-0.55, 0.58, regions.moisture(p) + grain * 0.15 + 0.42 * bank)
	var dirt := Color("927558").lerp(Color("74754e"), smoothstep(0.0, 0.51, wet))
	dirt = dirt.lerp(Color("3f5544"), smoothstep(0.44, 1.0, wet))
	var exposed := smoothstep(0.17, 0.53, slope + grain * 0.055)
	var rock := Color("8e7964").lerp(Color("676f66"), wet)
	var base := dirt.lerp(mix.tint(), 0.22).lerp(rock, exposed * 0.86)
	base = base.lerp(Color("485842"), bank * 0.46) * (1.0 + 0.078 * grain)
	var relief: float = sample.get("relief", 0.0)
	base = base.lerp(Color("4e412f"), 0.52 * smoothstep(0.32, 1.5, -relief))
	base = base.lerp(Color("a18c65"), 0.26 * smoothstep(0.52, 1.25, relief))
	base.a = 1.0
	return base.lerp(Color("716b54"), float(sample.river_bank) * 0.72)

func raw_height(x: float, z: float) -> float:
	return terrain(Vector2(x, z)).height

func terrain(p: Vector2) -> Dictionary:
	var region := regions.plan(regions.at(p))
	var clearance := region.clearance(p)
	var mix := regions.blend(p)
	var broad := macro.get_noise_2d(p.x, p.y)
	var folds := faults.get_noise_2d(p.x, p.y)
	var roll := medium.get_noise_2d(p.x, p.y)
	var grit := detail.get_noise_2d(p.x, p.y)
	var mesa := smoothstep(-0.18, -0.02, folds) + smoothstep(0.21, 0.32, folds)
	var ridge := 1.0 - smoothstep(0.0, 0.65, absf(folds))
	var height := mix.amount([
		6.0 + broad * 9.0 + roll * 2.6,
		7.0 + broad * 11.0 + roll * 3.5 + smoothstep(-0.10, 0.055, folds) * 33.0,
		2.0 + broad * 3.6 + roll * 1.0,
		8.0 + broad * 15.0 + roll * 5.0 + ridge * ridge * 43.0,
		4.0 + broad * 9.0 + roll * 2.3 + mesa * 19.0,
		4.0 + broad * 7.0 + roll * 3.0 + smoothstep(0.24, 0.65, absf(folds)) * 21.0
	]) + grit * 0.32
	var swell := swells.get_noise_2d(p.x, p.y)
	var crest := smoothstep(-0.04, 0.66, swell)
	# Local knolls in low country and taller rock shoulders on high ground.
	# Valley carving comes afterwards, so this cannot dam a channel.
	height += crest * mix.amount([3.8, 9.0, 2.8, 7.5, 8.0, 4.6])
	height = maxf(height, RIVER_LEVEL + 2.5)
	# The zero contour cuts across regions. Push it around each protected
	# lot on the same side as its centre. The warp dies inside its owner.
	var value := drainage.get_noise_2d(p.x, p.y)
	if clearance < 184.0:
		var center := regions.center(region.key)
		var side := -1.0 if drainage.get_noise_2d(center.x, center.y) < 0.0 else 1.0
		value = lerpf(side * 0.38, value, smoothstep(16, 184, clearance))
	var distance := absf(value) * 500.0
	var bank := 0.0
	var water := -INF
	if distance < 154.0:
		# A second, slower field changes valley reaches between dry cuts,
		# shallow fords and broad channels without breaking the waterline.
		var volume := smoothstep(-0.42, 0.52, discharge.get_noise_2d(p.x, p.y))
		var width := lerpf(7.0, 31.0, volume)
		var bed := RIVER_LEVEL + lerpf(1.4, -2.6, volume)
		var bank_height := RIVER_LEVEL + 1.7
		var channel := lerpf(bed, bank_height, smoothstep(width * 0.32, width + 7.0, distance))
		height = lerpf(channel, height, smoothstep(width + 7.0, width + 123.0, distance))
		# Raise occasional banks beyond the waterline. Leave low stretches
		# open for sight of the river and access to shallow crossings.
		var rim := smoothstep(width + 7.0, width + 29.0, distance) * (1.0 - smoothstep(width + 34.0, width + 82.0, distance))
		height += rim * 5.0 * smoothstep(-0.46, 0.32, swell) * volume
		bank = (1.0 - smoothstep(0.0, 3.5, absf(height - RIVER_LEVEL))) * volume
	if clearance < 155.0:
		height = lerpf(region.grade, height, smoothstep(7.0, 155.0, clearance))
	if height < RIVER_LEVEL: water = RIVER_LEVEL
	var reserved := clearance < 5.0 or is_finite(water)
	return {"height": height, "reserved": reserved, "occupied": reserved, "gravel": 0.0,
		"road": NO_ROAD, "water_height": water, "river_bank": bank, "track": 1.0,
		"mix": mix, "valley": distance, "clearance": clearance}

## Shape the final ground only. Route search, channel levels and site
## selection still see the original valley, even after cache eviction.
func _relief(p: Vector2, sample: Dictionary) -> float:
	var amount := smoothstep(7.0, 34.0, sample.clearance) * smoothstep(RIVER_LEVEL + 2.1, RIVER_LEVEL + 5.5, sample.height)
	if amount <= 0: return 0.0
	var mix: RegionPlanner.Blend = sample.mix
	var cut := erosion.get_noise_2dv(p)
	# A winding channel, raised lips and a longer side slope. A second,
	# independent field breaks up the banks with broad shallow saddles.
	var gap := smoothstep(-0.38, 0.32, clusters.get_noise_2dv(p))
	var bed := 1.0 - smoothstep(0.0, 0.235, absf(cut))
	var lip := 1.0 - smoothstep(0.0, 0.25, absf(absf(cut) - 0.29))
	var reach := mix.amount([0.83, 1.12, 0.65, 1.06, 1.16, 0.95])
	return amount * reach * ((lip * 0.57 - bed * 1.9) * lerpf(0.09, 1.0, gap) + cut * 1.2)

func rut_height(p: Vector2, road: Dictionary) -> float:
	if road.get("wear", 0.0) <= 0.0: return 0.0
	var d := absf(float(road.rut))
	var track := 1.0 - smoothstep(0.15, 1.06, absf(d - 1.55))
	var grain := wear.get_noise_2dv(p)
	var hole := smoothstep(0.18, 0.66, grain)
	var heave := 0.083 * wear.get_noise_2dv(p * 0.48)
	return road.wear * (1.0 - smoothstep(2.35, 3.45, d)) * (heave - track * (0.088 + 0.13 * hole) - 0.105 * hole)

func surface(x: float, z: float) -> Dictionary:
	var sample := terrain(Vector2(x, z))
	var key := tiles.at(Vector3(x, 0, z), profile)
	var road := road_query(x, z)
	sample.road = road
	var p := Vector2(x, z)
	# Open ground uses vertex alpha for the surviving trail. Return the
	# original earth, relief and plant clearance together at the broken end.
	var trace: float = road.get("trace", 1.0)
	sample.track = trace
	# Retain the fitted grade while tyres still contact dirt. Only the
	# off-road tail can follow the full drop into a nearby gully.
	var support := smoothstep(0.0, OpenRoad.BROKEN_TRACE, trace)
	if road.distance > 8.0 or support < 1.0:
		var relief := _relief(p, sample) * lerpf(1.0, smoothstep(8.0, 19.0, road.distance), support)
		var feature := details(key)
		if not feature.is_empty():
			var rect: Rect2 = feature.rect
			relief *= smoothstep(0.0, 4.0, p.distance_to(p.clamp(rect.position + Vector2.ONE * 4.0, rect.end - Vector2.ONE * 4.0)))
		sample.height += relief
		sample.relief = relief
	if road.distance < OpenRoad.FADE:
		var flat: float = road.width * 0.5 + 4.5
		var blend := 1.0 - smoothstep(flat, OpenRoad.FADE, road.distance)
		blend *= support * smoothstep(0, 8.0, sample.clearance)
		var target: float = road.height
		if road.crossing >= OpenRoad.Crossing.CULVERT:
			# Keep several metres of supported overlap at the deck joints.
			var opening := smoothstep(4.0, 11.0, road.inset)
			target = lerpf(target, minf(sample.height, target - 0.9), opening)
			if opening > 0.25: sample.road.edges = Color(12, 12, 12, 0)
		sample.height = lerpf(sample.height, target, blend)
		if road.get("wear", 0.0) > 0:
			road.wear *= smoothstep(0.45, 1.25, sample.height - RIVER_LEVEL) * smoothstep(0.0, 9.0, sample.clearance)
			sample.height += rut_height(p, road)
		sample.river_bank *= 1.0 - blend
		sample.water_height = RIVER_LEVEL if sample.height < RIVER_LEVEL else -INF
		sample.reserved = sample.reserved or road.distance < flat * support
	for site in locations.touching(key):
		if site.access == PoiDefinition.Access.FIXED and sample.clearance >= 15.0: continue
		var grade := site.grade_at(Vector2(x, z), self, sample.height)
		if grade.y <= 0: continue
		sample.height = lerpf(sample.height, grade.x, grade.y)
		if road.get("wear", 0.0) > 0: road.wear *= 1.0 - grade.y
		sample.occupied = sample.occupied or grade.z > 0
		sample.reserved = sample.reserved or sample.occupied
		if site.access in [PoiDefinition.Access.SPUR, PoiDefinition.Access.ROADSIDE]: sample.gravel = grade.y
		break
	var plan := details(key)
	if not plan.is_empty():
		var patch := WorldFeatures.apply_plan(plan, x, z, sample.height)
		if not patch.is_empty():
			sample.height = patch.height
			sample.occupied = sample.occupied or patch.reserved
			sample.reserved = sample.reserved or sample.occupied
			sample.river_bank = maxf(sample.river_bank, patch.bank)
			sample.water_height = maxf(sample.water_height, patch.water_height)
	return sample

## One bounded candidate. Its entire grading radius stays in this tile.
func details(key: Vector2i) -> Dictionary:
	if _details.has(key): return _details[key]
	var plan := _plan_details(key)
	if _details.size() >= 64: _details.erase(_details.keys()[0])
	_details[key] = plan
	return plan

func _plan_details(key: Vector2i) -> Dictionary:
	var random := regions.rng(key, "features")
	var roll := random.randf()
	if roll > 0.32: return {}
	var bounds := tiles.rect(key, profile)
	var p := bounds.get_center() + Vector2(random.randf_range(-28, 28), random.randf_range(-28, 28))
	var sample := terrain(p)
	var kind: int = sample.mix.pick(random.randf())
	var pond: bool = roll < WorldFeatures.POND_CHANCE[kind] * 0.22
	if not pond and roll > WorldFeatures.POND_CHANCE[kind] * 0.22 + WorldFeatures.FIELD_CHANCE[kind] * 0.18: return {}
	var options: Array = WorldFeatures.FIELD[kind]
	var type: String = options[random.randi_range(0, options.size() - 1)]
	if type == "fence_run" and not pond: return {}
	var radius := random.randf_range(8, 18) if pond else float(WorldFeatures.FIELD_RADIUS[type]) + 3.0
	var reach := radius * 1.35 + 14.0 if pond else radius
	for site in locations.touching(key):
		if site.distance_to(p) < reach + SitePlan.FADE: return {}
	if locations.near_road(p, reach + OpenRoad.FADE): return {}
	if sample.clearance < reach + 8.0 or sample.valley < 72.0: return {}
	var low: float = sample.height
	var high := low
	for i in 8:
		var edge := terrain(p + Vector2.from_angle(TAU * i / 8.0) * reach)
		if edge.valley < 55.0: return {}
		low = minf(low, edge.height)
		high = maxf(high, edge.height)
	if high - low > (4.0 if pond else 1.8) or (pond and low < RIVER_LEVEL + 3.0): return {}
	var plan := {"rect": Rect2(p, Vector2.ZERO).grow(reach), "ponds": [], "tracks": [], "pads": []}
	if pond:
		plan.ponds.append({"x": p.x, "z": p.y, "r": radius, "level": low - 0.20,
			"depth": random.randf_range(1, 2), "phase": random.randf() * TAU, "jetty": false})
	else:
		plan.pads.append({"x": p.x, "z": p.y, "r": radius, "type": type,
			"yaw": random.randf() * TAU, "seed": random.randi()})
	return plan

## A seam can be baked before the adjacent tile exists. Reproduce just the
## candidate's four lattice samples in that case, including exclusion flags.
func _tree_grid(point: Vector2) -> TerrainGrid:
	var step := profile.terrain_step
	var x := floorf(point.x / step) * step
	var z := ceilf(point.y / step) * step
	return TerrainGrid.from_samples([
		[surface(x, z), surface(x + step, z)],
		[surface(x, z - step), surface(x + step, z - step)]
	], x, z, step, step, true)

## A common stand field concentrates trunks and understory in the same
## patches. Separate placement streams leave gaps between individual stems.
func stand(p: Vector2) -> float:
	return smoothstep(-0.30, 0.26, groves.get_noise_2d(p.x, p.y) + 0.55 * clusters.get_noise_2d(p.x, p.y))

func trees(key: Vector2i, grid: TerrainGrid = null) -> Array[Dictionary]:
	if forest_cache.has(key): return forest_cache[key]
	var result: Array[Dictionary] = []
	var random := regions.rng(key, "trees")
	var bounds := tiles.rect(key, profile)
	var count := ceili(profile.chunk_length / 8.0)
	var spacing := profile.chunk_length / count
	for row in count:
		for column in count:
			var offset := Vector2(column + random.randf_range(0.08, 0.92), row + random.randf_range(0.08, 0.92))
			var p := bounds.position + offset * spacing
			var mix := regions.blend(p)
			var cover := stand(p)
			var chance := lerpf(mix.amount([0.008, 0.015, 0.01, 0.005, 0.006, 0.025]),
				mix.amount([0.23, 0.39, 0.26, 0.15, 0.16, 0.56]), cover)
			if random.randf() >= chance * profile.decoration_density: continue
			var lattice := grid if grid != null else _tree_grid(p)
			if not lattice.probe(p.x, p.y) or lattice.reserved or lattice.wet or lattice.normal.y < cos(deg_to_rad(40)): continue
			var kind := mix.pick(random.randf())
			var height := random.randf_range(9, 19) * (0.68 if kind == 3 else 1.0)
			result.append({"point": Vector3(p.x, lattice.height, p.y), "height": height,
				"width": random.randf_range(3.3, 4.8), "angle": random.randf_range(-PI, PI),
				"mesh_kind": TerrainLandforms.tree_for_kind(kind, random.randf())})
	remember_trees(key, result)
	return result

func remember_trees(key: Vector2i, planned: Array[Dictionary]) -> void:
	if not forest_cache.has(key) and forest_cache.size() >= 64:
		forest_cache.erase(forest_cache.keys()[0])
	forest_cache[key] = planned
