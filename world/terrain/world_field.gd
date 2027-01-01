extends RefCounted
class_name WorldField
## Pure world-coordinate queries on the infinite plane. Never depends on global
## RNG, loaded nodes or chunk load order, including across negative coordinates.
const RIVER_LEVEL := -5.0
## Metres beyond a road's shoulder before the ground is as soft as its surroundings.
const VERGE := 5.0
const FORD_DEPTH := 0.38
const DISPATCH := preload("res://core/dispatch/dispatch_profile.tres")
const BANK_FOOT := 8.5
const BANK_CREST := 15.0
const BANK_HEIGHT := 3.8
const NO_ROAD := {"distance": 1.0e8, "width": 0.0}
var world_seed: int
var profile: WorldProfile
var macro := FastNoiseLite.new()
var medium := FastNoiseLite.new()
var detail := FastNoiseLite.new()
var clusters := FastNoiseLite.new()
var forest_cache: Dictionary = {}
var destroyed_trees: Dictionary = {}
## Tile -> cell -> direction of tall grass an RV laid flat. Kept for this world
## only: checkpoints do not carry it, and loaded RVs press their own ground.
var pressed_grass: Dictionary[Vector2i, Dictionary] = {}
## Mines that went off, by id. Like pressed grass they last as long as the world does.
var spent_mines: Dictionary[String, bool] = {}
## Where the player left the road wrecks they shifted, by wreck ID. Session only.
var moved_wrecks: Dictionary[String, Transform3D] = {}
## Oriented boxes ([Transform3D, half extents]) a checkpoint restores things into. No wreck is built there.
var kept_clear: Array = []
var regions: RegionPlanner
var environment: EnvironmentField
var biomes: BiomeMap
var stands: ForestStands
var grass: GrassStands
var locations: SitePlanner
var lakes := RegionalLakes.new()
var tiles := ChunkLayout.new()
## Workers only resolving terrain away from a relay need no route search.
var opening: Dictionary:
	get:
		if opening.is_empty():
			var pair := RelayOpening.choose(self)
			opening = locations.relay(regions.plan(pair[0])).spawn_data()
			opening.second_id = SitePlanner.identity(pair[1], "relay")
		return opening
var drainage := FastNoiseLite.new()
var discharge := FastNoiseLite.new()
var faults := FastNoiseLite.new()
var swells := FastNoiseLite.new()
var erosion := FastNoiseLite.new()
var wear := FastNoiseLite.new()
var banks := FastNoiseLite.new()
var soil := FastNoiseLite.new()
var groves := FastNoiseLite.new()
var _details: Dictionary[Vector2i, Dictionary] = {}
var _earth: Dictionary[Vector2i, RelayEarth] = {}
var _blockades: Dictionary[String, Dictionary] = {}

func _init(value: int = 42, settings: WorldProfile = null) -> void:
	world_seed = value
	profile = settings if settings != null else WorldProfile.new()
	regions = RegionPlanner.new(value, profile)
	environment = EnvironmentField.new(regions)
	biomes = BiomeMap.new(regions)
	stands = ForestStands.new(self)
	grass = GrassStands.new(regions)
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
	banks.seed = regions.rng(Vector2i.ZERO, "verge_banks").randi()
	banks.frequency = 0.011
	banks.fractal_octaves = 1
	banks.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	soil.seed = regions.rng(Vector2i.ZERO, "country_5").randi()
	soil.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	soil.frequency = 0.0045
	soil.fractal_octaves = 2
	locations = SitePlanner.new(self)
	if profile.opening_shelter_id() == "relay": return
	# Use the authored shelter apron as the exit, facing north. Its building
	# root is at exactly (0, 0, 0), so four chunks share the same foundation.
	var frame := Transform3D(Basis(Vector3.BACK, Vector3.UP, Vector3.LEFT), Vector3.FORWARD * 49.0)
	var garage := {"index": 0, "id": "opening", "s": 0.0, "road": frame, "side": 1.0,
		"seed": regions.rng(Vector2i.ZERO, "opening").randi(), "placement": "roadside"}
	WalkInSites.configure(garage, profile.opening_shelter_id())
	garage.plan = SitePlan.new(value, garage.id, POIConfig.definition_for_site(garage),
		PoiDefinition.Access.FIXED, Vector2.ZERO, Vector2.UP, 0.0)
	opening = garage



## Seeded stream for content without a stable site or road identity. Domain
## names are stable identifiers; rename a domain to reroll only that content.
func seed_for(id: int, domain: String) -> int:
	return int(("world:%d:%d:%s" % [world_seed, id, domain]).hash())

func rng_for(id: int, domain: String) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_for(id, domain)
	return rng

func sites_at_tile(key: Vector2i) -> Array[Dictionary]:
	return locations.spawns(key)

## Every site whose lot touches a tile within `radius` of the point.
func sites_near(point: Vector3, radius: float) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var seen := {}
	for key in tiles.covering(AABB(point, Vector3.ZERO).grow(radius), profile):
		for site in locations.spawns(key):
			if seen.has(site.id): continue
			seen[site.id] = true
			result.append(site)
	return result

func grounds(site: SitePlan) -> RelayGrounds:
	var result := locations.grounds(site, relay_abandoned(site.id), func(p: Vector2) -> bool: return ScatterScenery.bare_soil(self, p))
	# The first delivery's supplies are laid out by the instanced interior.
	# Terrain samples come through here, so each plan is asked about only once.
	if not result.plan.has("instanced"):
		var region: Variant = RelayDirectory.region_key(site.id)
		result.plan.instanced = site.id == opening.id or (region != null and profile.relay_instanced(region))
	return result

## The relay whose clearing may hold p, or null.
func grounds_near(p: Vector2) -> RelayGrounds:
	var region := regions.plan(regions.at(p))
	if not region.relay: return null
	var distance := p.distance_to(region.station)
	if distance > RelayGrounds.REACH: return null
	var site := locations.relay(region)
	if distance > RelayGrounds.YARD_REACH and site.walk_distance(p) > RelayGrounds.COURT * 2.5: return null
	return grounds(site)

## The state a station starts the run with.
func relay_abandoned(id: String) -> bool:
	if id == opening.id: return false
	return RelayDemand.rolled_state(world_seed, id, DISPATCH, id == opening.get("second_id", "")) == RelayDemand.State.ABANDONED

func court_distance(x: float, z: float, site: Dictionary) -> float:
	return site.plan.distance_to(Vector2(x, z))

func scanner_field() -> WorldField:
	return WorldField.new(world_seed, profile.duplicate(true))

## The two strongest landforms and their mix, the shape older environment
## readers expect: Vector3(kind_a, kind_b, weight of b). Stage 6 replaces this.
func landform_at(x: float, z: float) -> Vector3:
	var mix := regions.blend(Vector2(x, z))
	var first := mix.weights.max_axis_index()
	var rest := mix.weights
	rest[first] = -1.0
	var second := rest.max_axis_index()
	var a: float = mix.weights[first]
	var b: float = maxf(mix.weights[second], 0.0)
	return Vector3(mix.kinds[first], mix.kinds[second], b / maxf(a + b, 0.0001))

func road_query(x: float, z: float) -> Dictionary:
	return locations.nearest(Vector2(x, z))

## Continuous bearing strength shared by tyre contacts and both mesh densities.
## The river cuts below the ordinary terrain floor. Away from its banks, only
## low, humid pockets collect enough water to turn loose soil into deep mud.
## Between roads and wild ground it rises over VERGE, wider than one mesh cell,
## so the edge of the mud never shows the terrain grid.
func softness(p: Vector2, height: float, road: Dictionary, contact: OpenRoad.Contact) -> float:
	if contact in [OpenRoad.Contact.ASPHALT, OpenRoad.Contact.GRAVEL]: return 0.0
	var low := 1.0 - smoothstep(0.0, 9.0, height)
	var bank := 1.0 - smoothstep(RIVER_LEVEL + 0.8, RIVER_LEVEL + 3.6, height)
	var wet := regions.moisture(p) + soil.get_noise_2dv(p) * 0.2
	var patch := detail.get_noise_2dv(p)
	var loose := smoothstep(0.12, 0.55, wet + 0.18 * low + 0.26 * patch)
	var mud := low * smoothstep(0.30, 0.59, wet + 0.24 * patch)
	var lake := lakes.at(self, p)
	if lake != null and p.distance_squared_to(lake.center) < lake.reach * lake.reach:
		bank = maxf(bank, 1.0 - smoothstep(-3.0, 6.0, lake.shore(p)))
	var amount := maxf(0.5 * loose + 0.5 * mud, bank)
	if amount <= 0.0: return 0.0
	var clearance := regions.plan(regions.at(p)).clearance(p)
	var natural := smoothstep(8.0, 21.0, clearance)
	if natural < 1.0:
		var relay := grounds_near(p)
		if relay != null:
			# Rises on the way in drain; the mud stays at their feet and in the hollows.
			var dry := smoothstep(0.1, 1.0, height - relay.site.building.origin.y)
			natural = maxf(natural, relay.soil_weight(p) * (1.0 - 0.75 * dry))
	amount *= natural
	# Packed tracks drain better. Keep junctions, crossings and their
	# approaches firm using the same margin as the ruts.
	if contact == OpenRoad.Contact.DIRT:
		amount *= 0.72 * road.get("wear", 0.0)
	else:
		amount *= _verge(height, road)
	return amount

## Packed ground beside a road: 0 at the shoulder, 1 in the open. Ground far
## below a deck and the lost end of a trail keep their natural strength.
func _verge(height: float, road: Dictionary) -> float:
	if not road.has("edges"): return 1.0
	var edges: Color = road.edges
	var out := minf(edges.r, minf(edges.g, edges.b)) - OpenRoad.SHOULDER
	if out <= 0.0 or out >= VERGE: return 1.0
	var packed := 1.0 - smoothstep(0.5, 2.0, absf(height - float(road.height)))
	packed *= smoothstep(OpenRoad.BROKEN_TRACE, 2.0 * OpenRoad.BROKEN_TRACE, road.get("trace", 1.0))
	return lerpf(1.0, smoothstep(0.0, VERGE, out), packed)

## For the terrain shader: signed offset from a loose road's centreline, softness,
## decay of a paved road or depth of a dirt road's hollows, and metres along the road.
func track_data(p: Vector2, sample: Dictionary) -> Color:
	var road: Dictionary = sample.road
	var result := Color(0, softness(p, sample.height, road, OpenRoad.contact(road, sample.height)), 0, 0)
	if not road.has("paint"): return result
	var paint: Dictionary = road.paint
	result.r = paint.side if paint.kind == OpenRoad.Kind.COUNTY else road.rut
	result.b = road.wear * _hollow(p) if paint.kind == OpenRoad.Kind.DIRT else paint.decay
	result.a = paint.station
	return result

## Where the surface of a worn dirt road has sunk, 0 to 1.
func _hollow(p: Vector2) -> float:
	return smoothstep(0.18, 0.66, wear.get_noise_2dv(p))

## Rock exposure and dampness for the terrain shader, footsteps and fog.
## Raw terrain samples carry no biome and fall back to the landform tables.
func surface_weights(sample: Dictionary) -> Vector2:
	var biome: BiomeMap.BiomeBlend = sample.get("biome")
	if biome != null: return Vector2(biome.amount(&"rock"), biome.amount(&"moisture"))
	var mix: RegionPlanner.Blend = sample.mix
	return Vector2(mix.amount(TerrainLandforms.ROCK_EXPOSURE), mix.amount(TerrainLandforms.MOISTURE))

func biome_at(p: Vector2, mix: RegionPlanner.Blend = null) -> BiomeMap.BiomeBlend:
	return biomes.at(p, mix)

func soil_at(p: Vector2, biome: BiomeMap.BiomeBlend) -> EnvironmentField.Sample:
	var result := environment.sample(p)
	result.apply_biomes(biome)
	# Organic litter covers loose grains under living crowns. This uses
	# the continuous stand field, so no tile needs its neighbour's trees.
	var litter := smoothstep(0.0, 0.55, biome.amount(&"canopy")) * lerpf(0.35, 0.95, stand(p))
	var covered := result.soil[EnvironmentField.Soil.SAND] * litter
	result.soil[EnvironmentField.Soil.SAND] -= covered
	result.soil[EnvironmentField.Soil.LOAM] += covered
	result.paint.a *= 1.0 - litter
	return result

## Slope is rise over run from the same height stencil as the mesh normal.
func ground_tint(p: Vector2, sample: Dictionary, slope: float, ground: EnvironmentField.Sample = null) -> Color:
	var mix: RegionPlanner.Blend = sample.mix
	var grain := soil.get_noise_2dv(p)
	var bank := (1.0 - smoothstep(12.0, 113.0, sample.valley)) * (1.0 - smoothstep(-3.0, 6.0, sample.height))
	var wet := smoothstep(-0.55, 0.58, regions.moisture(p) + grain * 0.15 + 0.42 * bank)
	var dirt := Color("927558").lerp(Color("74754e"), smoothstep(0.0, 0.51, wet))
	dirt = dirt.lerp(Color("3f5544"), smoothstep(0.44, 1.0, wet))
	var exposed := smoothstep(0.17, 0.53, slope + grain * 0.055)
	# Cuts and banks along a road are heaped soil. Bare rock there would leave the
	# level verge as a strip of another colour.
	if sample.has("road"): exposed *= lerpf(0.3, 1.0, smoothstep(14.0, 30.0, sample.road.distance))
	var rock := Color("8e7964").lerp(Color("676f66"), wet)
	var base := dirt.lerp(mix.tint(), 0.22)
	var biome: BiomeMap.BiomeBlend = sample.get("biome")
	if biome == null: biome = biomes.at(p, mix)
	if ground == null: ground = soil_at(p, biome)
	var paint := ground.paint
	if paint.a > 0.0:
		var share := paint.a * (1.0 - 0.6 * bank)
		paint.a = 1.0
		base = base.lerp(paint * (1.0 + 0.05 * grain), share)
	base = base.lerp(rock, exposed * 0.86)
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
		# Noise is exactly zero on its lattice, which includes the world origin. Only
		# rounding would pick a side there, so read the slope just west of it.
		if region.key == Vector2i.ZERO: center.x -= 16.0
		var side := -1.0 if drainage.get_noise_2d(center.x, center.y) < 0.0 else 1.0
		value = lerpf(side * 0.38, value, smoothstep(16, 184, clearance))
	var distance := absf(value) * 500.0
	var bank := 0.0
	var water := -INF
	var flow := 0.0
	if distance < 154.0:
		# A second, slower field changes valley reaches between dry cuts,
		# shallow fords and broad channels without breaking the waterline.
		var volume := smoothstep(-0.42, 0.52, discharge.get_noise_2d(p.x, p.y))
		flow = volume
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
	var natural := height
	if clearance < RelayEarth.REACH:
		height = lerpf(region.grade, height, smoothstep(7.0, RelayEarth.REACH, clearance))
	if height < RIVER_LEVEL: water = RIVER_LEVEL
	var reserved := clearance < 5.0 or is_finite(water)
	return {"height": height, "reserved": reserved, "occupied": reserved, "gravel": 0.0,
		"road": NO_ROAD, "water_height": water, "river_bank": bank, "track": 1.0,
		"mix": mix, "valley": distance, "clearance": clearance, "natural": natural, "flow": flow}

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

## Earth thrown up beside a road: banks in stretches of some tens of metres with
## gaps to drive out through. They hide the country until the road opens it.
func _verge_bank(p: Vector2, sample: Dictionary, key: Vector2i) -> float:
	var road: Dictionary = sample.road
	if road.distance <= BANK_FOOT or road.distance >= SitePlanner.RANGE or is_finite(sample.water_height): return 0.0
	var amount := smoothstep(-0.36, 0.08, banks.get_noise_2dv(p)) * smoothstep(120.0, 220.0, p.length())
	amount *= smoothstep(12.0, SitePlanner.RANGE, road.other_distance) * smoothstep(34.0, 54.0, road.station) * road.trace
	# Reaches with water stay open: the driver has to read the banks and the crossing.
	amount *= smoothstep(RIVER_LEVEL + 0.6, RIVER_LEVEL + 1.3, sample.height) * maxf(1.0 - smoothstep(0.15, 0.3, sample.flow), smoothstep(24.0, 60.0, sample.valley))
	if amount <= 0.0: return 0.0
	if profile.road_blockades(): amount *= _way_around(p, road)
	for site in locations.touching(key): amount *= smoothstep(SitePlan.FLAT, SitePlan.FADE * 1.5, site.distance_to(p))
	return amount * BANK_HEIGHT * smoothstep(BANK_FOOT, BANK_CREST, road.distance) * (1.0 - smoothstep(BANK_CREST + 1.0, SitePlanner.RANGE, road.distance))

## Banks stay away from a road that wrecks close, so the RV can go around them.
func _way_around(p: Vector2, road: Dictionary) -> float:
	var path := locations.road_named(p, road.id)
	var result := 1.0
	var middle := floori(road.station / RoadBlockades.SPAN)
	for span in range(middle - 1, middle + 2):
		var id := "%s:%d" % [road.id, span]
		if not _blockades.has(id):
			if _blockades.size() >= 256: _blockades.erase(_blockades.keys()[0])
			_blockades[id] = RoadBlockades.slot(self, path, span)
		var place: Dictionary = _blockades[id]
		if place.is_empty() or not place.closed: continue
		result = minf(result, smoothstep(RoadBlockades.CLOSED_REACH + 4.0, RoadBlockades.CLOSED_REACH + 24.0, absf(road.station - place.s)))
	return result

func _earth_at(p: Vector2) -> RelayEarth:
	var region := regions.plan(regions.at(p))
	if not region.relay: return null
	if not _earth.has(region.key):
		if _earth.size() >= 16: _earth.erase(_earth.keys()[0])
		_earth[region.key] = RelayEarth.new(self, region)
	return _earth[region.key]

## Metres to the nearest pond or field. Each lies inside its own tile.
func _feature_distance(p: Vector2, key: Vector2i) -> float:
	var best := INF
	for x in range(-1, 2):
		for y in range(-1, 2):
			var plan := details(key + Vector2i(x, y))
			if plan.is_empty(): continue
			var rect: Rect2 = plan.rect
			best = minf(best, p.distance_to(p.clamp(rect.position, rect.end)))
	return best

func rut_height(p: Vector2, road: Dictionary) -> float:
	if road.get("wear", 0.0) <= 0.0: return 0.0
	var d := absf(float(road.rut))
	var track := 1.0 - smoothstep(0.15, 1.06, absf(d - 1.55))
	var hole := _hollow(p)
	var heave := 0.083 * wear.get_noise_2dv(p * 0.48)
	return road.wear * (1.0 - smoothstep(2.35, 3.45, d)) * (heave - track * (0.088 + 0.13 * hole) - 0.105 * hole)

func surface(x: float, z: float) -> Dictionary:
	var sample := terrain(Vector2(x, z))
	var key := tiles.at(Vector3(x, 0, z), profile)
	var road := road_query(x, z)
	sample.road = road
	var p := Vector2(x, z)
	if sample.clearance < RelayEarth.REACH and not is_finite(sample.water_height):
		var earth := _earth_at(p)
		if earth != null: sample.height += earth.offset(p, sample, road.distance, _feature_distance(p, key))
	sample.biome = biomes.at(p, sample.mix)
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
	sample.height += _verge_bank(p, sample, key)
	for site in locations.touching(key):
		if site.access == PoiDefinition.Access.FIXED and sample.clearance >= 15.0: continue
		var grade := site.grade_at(Vector2(x, z), self, sample.height)
		if grade.y <= 0: continue
		# RelayEarth levels a station's ground where the building, court and drive need it.
		if site.definition.exterior != PoiDefinition.Exterior.RELAY: sample.height = lerpf(sample.height, grade.x, grade.y)
		if road.get("wear", 0.0) > 0: road.wear *= 1.0 - grade.y
		sample.occupied = sample.occupied or grade.z > 0
		sample.reserved = sample.reserved or sample.occupied
		if site.access in [PoiDefinition.Access.SPUR, PoiDefinition.Access.ROADSIDE]: sample.gravel = grade.y
		break
	if sample.reserved and not is_finite(sample.water_height):
		var relay := grounds_near(p)
		if relay != null and road.distance >= (road.width * 0.5 + 4.5) * support:
			# Still reserved for everything except plants.
			var gap := relay.gap(relay.local(p))
			sample.overgrown = gap > 0.0
			sample.gravel *= 1.0 - smoothstep(0.0, 4.0, gap)
			var sand := soil_at(p, sample.biome).soil[EnvironmentField.Soil.SAND]
			if sand > 0.3: sample.height += relay.drift(relay.local(p), relay_abandoned(relay.site.id)) * smoothstep(0.3, 0.6, sand)
		if relay != null and relay.site.walk > 0.0:
			var turn := relay.turnaround(p)
			if turn < 3.0:
				var worn := 1.0 - smoothstep(-6.0, 3.0, turn + wear.get_noise_2dv(p) * 3.0)
				sample.gravel = maxf(sample.gravel, 0.65 * worn)
	if sample.clearance < RelayEarth.REACH and road.distance > 8.0 and not is_finite(sample.water_height):
		var station := grounds_near(p)
		var cut := station.front.dig(station.local(p)) if station != null and not station.front.runs.is_empty() else 0.0
		if cut != 0.0:
			sample.trench = maxf(cut * smoothstep(8.0, 14.0, road.distance), minf(0.0, RIVER_LEVEL + 1.5 - sample.height))
			sample.height += sample.trench
			sample.relief = sample.trench
			if sample.trench < -0.35: # Plants grow over a stretch that has filled up.
				sample.reserved = true
				sample.overgrown = false
	var lake := lakes.at(self, p)
	if lake != null: lake.apply(p, sample)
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
	var biome: Biome = BiomeCatalog.biomes()[biomes.at(p, sample.mix).pick(random.randf())]
	var pond: bool = roll < biome.pond_chance * 0.22
	if not pond and roll > biome.pond_chance * 0.22 + biome.field_chance * 0.18: return {}
	var options := biome.fields
	var type: String = options[random.randi_range(0, options.size() - 1)]
	if type == "fence_run" and not pond: return {}
	var radius := random.randf_range(8, 18) if pond else float(WorldFeatures.FIELD_RADIUS[type]) + 3.0
	var reach := radius * 1.35 + 14.0 if pond else radius
	var lake := lakes.at(self, p)
	if lake != null and lake.center.distance_to(p) < lake.reach + reach: return {}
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

## Chance that a tree lattice point at p holds a trunk, before decoration density.
func tree_chance(p: Vector2, biome: BiomeMap.BiomeBlend = null) -> float:
	if biome == null: biome = biomes.at(p)
	var density := Vector2.ZERO
	var list := BiomeCatalog.biomes()
	for i in biome.ids.size(): density += list[biome.ids[i]].tree_density * biome.weights[i]
	return lerpf(density.x, density.y, stand(p))

## Trees rooted in a tile, planned from world-seeded stands (ForestStands).
## The cache holds plans only; the destruction ledger is applied by builders.
func trees(key: Vector2i, grid: TerrainGrid = null) -> Array[Dictionary]:
	if forest_cache.has(key): return forest_cache[key]
	var result := stands.plan(key, grid)
	remember_trees(key, result)
	return result

func remember_trees(key: Vector2i, planned: Array[Dictionary]) -> void:
	if not forest_cache.has(key) and forest_cache.size() >= 64:
		forest_cache.erase(forest_cache.keys()[0])
	forest_cache[key] = planned


func height_at(x: float, z: float) -> float:
	return float(surface(x, z).height)

func normal_at(x: float, z: float) -> Vector3:
	return Vector3(height_at(x - 0.5, z) - height_at(x + 0.5, z), 1.0, height_at(x, z - 0.5) - height_at(x, z + 0.5)).normalized()

static func _bank_height(height: float, distance: float, local: Vector3, bounds: AABB) -> float:
	if distance <= 0.0: return 0.0
	var half_width := bounds.size.x * 0.5
	var half_depth := bounds.size.z * 0.5
	var side_bank := (1.0 - smoothstep(4.0, 14.0, absf(absf(local.x - bounds.get_center().x) - half_width - 12.0))) * (1.0 - smoothstep(half_depth - 3.0, half_depth + 11.0, absf(local.z - bounds.get_center().z)))
	var rear_bank := (1.0 - smoothstep(4.0, 15.0, absf(local.z - bounds.position.z + 10.0))) * (1.0 - smoothstep(half_width + 4.0, half_width + 20.0, absf(local.x - bounds.get_center().x)))
	return lerpf(height, 5.0, maxf(side_bank, rear_bank) * smoothstep(0.0, 6.0, distance))

## The old garage opening, used by the cheat and demo worlds: a level garage and
## forecourt with earth against its sides and rear. Measured in shelter space.
func _starting_shelter_surface(x: float, z: float, height: float) -> Dictionary:
	var site := opening
	var world_influence: AABB = site.bounds.grow(40.0)
	if x < world_influence.position.x or x > world_influence.end.x or z < world_influence.position.z or z > world_influence.end.z:
		return {"height": height, "reserved": false}
	var point := Vector3(x, 0, z)
	var local: Vector3 = site.building.affine_inverse() * point
	var distance := WalkInSites.court_distance(point, site)
	var reserved := distance < 4.0
	var bounds: AABB = POIConfig.definition(&"starting_shelter").building_bounds
	height = _bank_height(height, distance, local, bounds)
	# Concrete tops are authored at zero. Every grid vertex supporting a slab
	# edge triangle must stay below it, including vertices outside its footprint.
	# Keep a full grid cell of recessed backing, then blend over another cell.
	var garage_edge := maxf(absf(local.x) - 10.4, absf(local.z + 0.2) - 14.2)
	var apron_edge := maxf(absf(local.x) - 16.0, maxf(14.0 - local.z, local.z - 44.0))
	var slab_recess := 1.0 - smoothstep(profile.terrain_step, profile.terrain_step * 2.0, minf(garage_edge, apron_edge))
	height = lerpf(height, -0.08, slab_recess)
	reserved = reserved or slab_recess > 0.0
	# Keep the rear barrier vegetation clear of the garage.
	var ridge := 1.0 - smoothstep(3.0, 16.0, absf(local.z + 20.0))
	if ridge > 0.0 and absf(local.x) < 40.0:
		reserved = true
	if absf(local.x) <= 25.0 and -local.z >= 14.0 and -local.z <= 29.0:
		height = 0.0
		reserved = true
	return {"height": height, "reserved": reserved}
