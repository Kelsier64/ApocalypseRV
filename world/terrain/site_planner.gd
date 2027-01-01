extends RefCounted
class_name SitePlanner
## Resolve a bounded set of raw candidates, never a neighbour's winners.
## Each worker owns these caches. The field owns this planner.
const Role := PoiDefinition.Role
const Access := PoiDefinition.Access
const VERSIONS := {"location": 1, "count": 1, "role": 1, "terrain": 1, "definition": 1, "access": 1, "relay_walk": 1}
const NO_WALK_SHARE := 0.2
const MIN_WALK := 40.0
const MAX_WALK := 200.0
const LIMIT := 48
const REACH := 120.0 # root to furthest corner including grading
var _owner: WeakRef
var field: WorldField:
	get: return _owner.get_ref()
var regions: RegionPlanner
var profile: WorldProfile
var _raw: Dictionary[Vector2i, Array] = {}
var _roads: Dictionary[Vector2i, Array] = {}
var _resolved: Dictionary[Vector2i, RegionalRoads] = {}
var _tiles: Dictionary[Vector2i, Array] = {}
var _relays: Dictionary[Vector2i, SitePlan] = {}
var _grounds: Dictionary[String, RelayGrounds] = {}
var peak_reads := 0
var peak_ring := 0

func _init(world: WorldField) -> void:
	_owner = weakref(world)
	profile = world.profile
	regions = world.regions

## Copy cache indices only, before scheduling a worker or after joining it.
## Values are immutable after publication. Never share mutable dictionaries.
func reuse(other: SitePlanner) -> void:
	for layer in [[_raw, other._raw], [_resolved, other._resolved], [_roads, other._roads]]:
		for key: Vector2i in layer[1]:
			if layer[0].has(key): continue
			if layer[0].size() >= LIMIT: layer[0].erase(layer[0].keys()[0])
			layer[0][key] = layer[1][key]
	# Growing a building takes tens of milliseconds. Workers hand theirs over.
	for id in other._grounds:
		if not _grounds.has(id): _keep_grounds(id, other._grounds[id])

func grounds(site: SitePlan, abandoned: bool, bare: Callable) -> RelayGrounds:
	if not _grounds.has(site.id): _keep_grounds(site.id, RelayGrounds.new(site, abandoned, bare))
	return _grounds[site.id]

func _keep_grounds(id: String, value: RelayGrounds) -> void:
	if _grounds.size() >= 8: _grounds.erase(_grounds.keys()[0])
	_grounds[id] = value

func _rng(identity: String, domain: String) -> RandomNumberGenerator:
	return SitePlan.random_for(regions.world_seed, identity, domain, VERSIONS[domain])

static func matches(data: PoiDefinition, region: String, terrain: String, biome: String) -> bool:
	return (data.weight > 0 and (data.region_tags.is_empty() or region in data.region_tags)
		and (data.terrain_tags.is_empty() or terrain in data.terrain_tags)
		and (data.biome_tags.is_empty() or biome in data.biome_tags))

func _pick(id: String, role: int, modes: int, region: RegionPlanner.Region, terrain: String) -> PoiDefinition:
	var pool: Array[PoiDefinition] = []
	var weights := PackedFloat32Array()
	for data: PoiDefinition in POIConfig.DEFINITIONS:
		if data.role != role or not (data.access_modes & modes): continue
		if not matches(data, RegionPlanner.ACCESS_NAMES[region.access], terrain, profile.biome_tag): continue
		pool.append(data)
		weights.append(data.weight)
	if pool.is_empty(): return null
	return pool[_rng(id, "definition").rand_weighted(weights)]

static func identity(key: Vector2i, slot: String) -> String:
	return "region:%d,%d:slot:%s" % [key.x, key.y, slot]

## The relay faces the reserved corridor. Even the fallback footprint fits
## inside the protected disc. Only raw heights are read during placement.
func relay(region: RegionPlanner.Region) -> SitePlan:
	if not region.relay: return null
	if _relays.has(region.key): return _relays[region.key]
	if _relays.size() >= LIMIT: _relays.erase(_relays.keys()[0])
	var result := _place_relay(region)
	result.staged_seed = profile.relay_seed(region.key)
	result.family = RelayDirectory.silhouette(regions.world_seed, region.key, profile) if result.staged_seed < 0 else MegashelterPlan.family_of(result.staged_seed)
	_approach(result, region)
	result.perimeter = profile.relay_perimeter(region.key)
	_relays[region.key] = result
	return result

func _approach(site: SitePlan, region: RegionPlanner.Region) -> void:
	var distance := profile.relay_walk(region.key)
	if distance < 0.0:
		var random := _rng(site.id, "relay_walk")
		if random.randf() < NO_WALK_SHARE: return
		distance = random.randf_range(MIN_WALK, MAX_WALK)
	var local := MegashelterPlan.door(site.spawn_data().seed)
	var root := Vector2(site.building.origin.x, site.building.origin.z)
	var door := root + site.right * local.x + site.front * local.y
	# Intersect the door's radius with the protected centreline. The building
	# may be offset, and a stepped entrance need not be centred on its wall.
	var delta := door - region.station
	var along := delta.dot(site.front) + sqrt(maxf(0.0, distance * distance - delta.dot(site.right) ** 2))
	var available := region.station.distance_to(_outpost(region).connection) - RegionalRoads.MIN_LINK
	site.connection = region.station + site.front * minf(along, available)
	site.parking = site.connection + site.front * RelayGrounds.COURT
	site.door_court = door + site.front * RelayGrounds.COURT_OFFSET
	site.walk = door.distance_to(site.connection)

func _place_relay(region: RegionPlanner.Region) -> SitePlan:
	var id := identity(region.key, "relay")
	var data := POIConfig.definition(&"modular_megashelter")
	var facing := region.station.direction_to(region.outpost)
	var random := _rng(id, "location")
	for attempt in 3:
		var offset := Vector2.from_angle(random.randf_range(-PI, PI)) * random.randf_range(1, 7)
		var candidate := SitePlan.new(regions.world_seed, id, data, Access.ROADSIDE,
			region.station + offset, facing, region.grade)
		if suitable(candidate, true): return candidate
	return SitePlan.new(regions.world_seed, id, data, Access.ROADSIDE, region.station, facing, region.grade)

func _outpost(region: RegionPlanner.Region) -> SitePlan:
	var id := identity(region.key, "outpost")
	var terrain := regions.blend(region.outpost).dominant()
	var data := _pick(id, Role.SCAVENGE, Access.ROADSIDE, region, TerrainLandforms.KINDS[terrain])
	return SitePlan.new(regions.world_seed, id, data, Access.ROADSIDE, region.outpost,
		region.outpost.direction_to(region.station), region.grade)

func suitable(site: SitePlan, protected := false) -> bool:
	var half := site.footprint.size * 0.5 + Vector2.ONE * SitePlan.FLAT
	# Reserved yards already have a guaranteed grade. Verify their edges.
	var nx := 1 if protected else ceili(half.x / 5.0)
	var nz := 1 if protected else ceili(half.y / 5.0)
	var low := site.building.origin.y
	var high := low
	for i in range(-nx, nx + 1):
		for j in range(-nz, nz + 1):
			var p := site.center + site.right * (half.x * i / nx) + site.front * (half.y * j / nz)
			var sample := field.terrain(p)
			if sample.valley < 80 or is_finite(sample.water_height): return false
			if protected:
				if sample.clearance > 0 or absf(sample.height - site.building.origin.y) > 0.001: return false
			elif sample.clearance < SitePlan.FADE: return false
			if site.access != Access.WILD and regions.plan(regions.at(p)).access == RegionPlanner.Access.WILDERNESS:
				return false
			low = minf(low, sample.height)
			high = maxf(high, sample.height)
			if high - low > 4.0: return false
	site.bounds.position.y += (high + low) * 0.5 - site.building.origin.y
	site.building.origin.y = (high + low) * 0.5
	return true

func _candidate(region: RegionPlanner.Region, id: String, wild: bool) -> SitePlan:
	var roll := _rng(id, "role").randf()
	var role := Role.SCAVENGE
	if not wild and roll < 0.22: role = Role.SUPPLY
	elif roll > 0.87: role = Role.DEEP
	var random := _rng(id, "location")
	var modes := Access.WILD if wild else Access.ROADSIDE | Access.SPUR
	for attempt in 24:
		var p := regions.center(region.key) + (Vector2(random.randf(), random.randf()) - Vector2.ONE * 0.5) * profile.region_size
		var front := Vector2.from_angle(random.randf_range(-PI, PI))
		if not wild:
			var toward := p.direction_to(regions.center(region.key))
			if not toward.is_zero_approx(): front = toward.rotated(front.x * 0.55)
		var sample := field.terrain(p)
		if sample.clearance < 24 or sample.valley < 88: continue
		var terrain: int = sample.mix.pick(_rng(id, "terrain").randf())
		var data := _pick(id, role, modes, region, TerrainLandforms.KINDS[terrain])
		if data == null: continue
		var allowed := data.access_modes & modes
		if allowed == (Access.ROADSIDE | Access.SPUR):
			allowed = Access.ROADSIDE if _rng(id, "access").randf() < 0.65 else Access.SPUR
		var site := SitePlan.new(regions.world_seed, id, data, allowed, p, front, sample.height)
		# Keep grading inside the owning region, including the lead-in.
		var area := Rect2(regions.center(region.key) - Vector2.ONE * profile.region_size * 0.5,
			Vector2.ONE * profile.region_size).grow(-SitePlan.FADE)
		var bounds := site.bounds
		if not area.encloses(Rect2(bounds.position.x, bounds.position.z, bounds.size.x, bounds.size.z)): continue
		if not wild and not area.has_point(site.connection + site.front * RegionalRoads.LEAD): continue
		if suitable(site): return site
	return null

func _candidates(key: Vector2i) -> Array[SitePlan]:
	if _raw.has(key): return _raw[key]
	var region := regions.plan(key)
	var result: Array[SitePlan] = []
	if key == Vector2i.ZERO and profile.opening_shelter_id() == "starting_shelter": result.append(field.opening.plan)
	if region.relay:
		result.append(relay(region))
		result.append(_outpost(region))
	for wild: bool in [false, true]:
		if not wild and region.access == RegionPlanner.Access.WILDERNESS: continue
		var target := (profile.wild_density if wild else profile.connected_density) * pow(profile.region_size / 1000.0, 2)
		var pool := "wild" if wild else "connected"
		var count := floori(target + _rng(identity(key, pool), "count").randf())
		var first := 1 if region.relay and not wild else 0
		for index in range(first, count):
			var item := _candidate(region, identity(key, pool + str(index)), wild)
			if item != null: result.append(item)
	if _raw.size() >= LIMIT: _raw.erase(_raw.keys()[0])
	_raw[key] = result
	return result

static func defeats(a: SitePlan, b: SitePlan) -> bool:
	if a == b or a.id == b.id: return false
	if a.id.ends_with(":outpost"): return a.overlaps(b, SitePlan.FADE)
	if a.role > b.role or (a.role == b.role and a.id > b.id): return false
	return a.overlaps(b, SitePlan.FADE)

func _keys(rect: Rect2) -> Array[Vector2i]:
	var first := regions.at(Vector2(rect.position.x, rect.end.y))
	var last := regions.at(Vector2(rect.end.x, rect.position.y))
	return field.tiles.span(first, last)

## Resolve only regions that might contribute a carrier at the tuned frequency.
## Rejected lots do not broadcast.
func tuned_sites(point: Vector2, frequency: int) -> Array[SitePlan]:
	var result: Array[SitePlan] = []
	for key in _keys(Rect2(point, Vector2.ZERO).grow(SignalSurvey.RANGE)):
		for site in _candidates(key):
			if site.access == Access.FIXED or site.id.ends_with(":relay"): continue
			if absi(SurveyAntenna.frequency_of(site) - frequency) > SignalSurvey.LOCK_TOLERANCE: continue
			if site in plan(key): result.append(site)
	return result

func plan(key: Vector2i) -> Array[SitePlan]:
	return network(key).sites

func links(key: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for neighbour in network(key).arms:
		if network(neighbour).arms.has(key): result.append(neighbour)
	return result

func roads(key: Vector2i) -> Array[OpenRoad]:
	var net := network(key)
	if net.local.is_empty(): return []
	# The base plan may have been evicted independently of the published roads.
	if _roads.has(key) and _roads[key][0] == net.local[0]: return _roads[key].duplicate()
	var result := net.local.duplicate()
	for neighbour in links(key): result.append(net.arms[neighbour])
	preload("res://world/terrain/forest_routes.gd").new().extend(field, key, net, result)
	if _roads.size() >= LIMIT: _roads.erase(_roads.keys()[0])
	_roads[key] = result
	return result.duplicate()

func network(key: Vector2i) -> RegionalRoads:
	if _resolved.has(key): return _resolved[key]
	var result: Array[SitePlan] = []
	var read := {key: true}
	for site in _candidates(key):
		var keep := true
		# Anchors and the one mandatory local destination have guaranteed lots.
		if site.role != Role.ANCHOR and site.id != identity(key, "outpost"):
			for neighbour in _keys(Rect2(site.center, Vector2.ZERO).grow(REACH * 2)):
				read[neighbour] = true
				var offset := (neighbour - key).abs()
				peak_ring = maxi(peak_ring, maxi(offset.x, offset.y))
				for other in _candidates(neighbour):
					if defeats(other, site):
						keep = false
						break
				if not keep: break
		if keep: result.append(site)
	peak_reads = maxi(peak_reads, read.size())
	if _resolved.size() >= LIMIT: _resolved.erase(_resolved.keys()[0])
	var net := RegionalRoads.new()
	net.build(field, key, result)
	_resolved[key] = net
	return net

## Tile lists include all intersecting foundations regardless of load order.
func touching(cell: Vector2i) -> Array[SitePlan]:
	if _tiles.has(cell): return _tiles[cell]
	var rect := field.tiles.rect(cell, profile)
	var result: Array[SitePlan] = []
	for key in _keys(rect.grow(REACH)):
		for site in plan(key):
			var box := site.bounds
			var area := Rect2(box.position.x, box.position.z, box.size.x, box.size.z)
			if area.grow(SitePlan.FADE * 1.5).intersects(rect, true): result.append(site)
	if _tiles.size() >= 128: _tiles.erase(_tiles.keys()[0])
	_tiles[cell] = result
	return result

func spawns(cell: Vector2i, owned_only := false) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for site in touching(cell):
		if owned_only and field.tiles.at(site.building.origin, profile) != cell: continue
		result.append(field.opening if site.access == Access.FIXED else site.spawn_data())
	return result

func relays(point: Vector2, radius: float) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for key in _keys(Rect2(point, Vector2.ZERO).grow(radius)):
		var site := relay(regions.plan(key))
		if site != null: result.append(site.spawn_data())
	return result

## A sub-tile index limits terrain and tyre queries to short segment runs.
## Each entry covers the entire bucket plus the maximum earthwork radius.
const BUCKET := 50.0
## Distance past a paved edge that still carries that road for the ground material.
const PAINT_REACH := 4.5
const RANGE := 24.0
var _buckets: Dictionary[Vector2i, Array] = {}

func _segments(cell: Vector2i) -> Array:
	if _buckets.has(cell): return _buckets[cell]
	var rect := Rect2(Vector2(cell) * BUCKET, Vector2.ONE * BUCKET).grow(RANGE)
	var result := []
	for key in _keys(rect):
		for road in roads(key):
			if not road.bounds.intersects(rect, true): continue
			var first := -1
			for i in range(1, road.points.size()):
				var segment := Rect2(road.points[i-1], Vector2.ZERO).expand(road.points[i])
				if segment.intersects(rect, true):
					if first < 0: first = i
				elif first >= 0:
					result.append([road, first, i])
					first = -1
			if first >= 0: result.append([road, first, road.points.size()])
	if _buckets.size() >= 512: _buckets.erase(_buckets.keys()[0])
	_buckets[cell] = result
	return result

func nearest(p: Vector2) -> Dictionary:
	var runs := _segments(Vector2i((p / BUCKET).floor()))
	if runs.is_empty(): return WorldField.NO_ROAD
	var best := RANGE
	var second := RANGE
	var found: OpenRoad
	var station := 0.0
	var level := 0.0
	var tangent := Vector2.ZERO
	var edges := Color(12, 12, 12, 0)
	var sides := Vector3.ZERO
	var stations := Vector3.ZERO
	var owners: Array[OpenRoad] = [null, null, null]
	var rut := 0.0
	var sum := 0.0
	var weight := 0.0
	for run: Array in runs:
		var road: OpenRoad = run[0]
		var index := -1
		var dist := RANGE * RANGE
		var offset := Vector2.ZERO
		for i in range(run[1], run[2]):
			var delta := p - Geometry2D.get_closest_point_to_segment(p, road.points[i-1], road.points[i])
			if delta.length_squared() < dist:
				dist = delta.length_squared()
				index = i
				offset = delta
		if index < 0: continue
		var distance := sqrt(dist)
		var a := road.points[index-1]
		var axis := (road.points[index] - a).normalized()
		var t := clampf((p - a).dot(axis) / a.distance_to(road.points[index]), 0.0, 1.0)
		if road.tangent(index-1).dot(road.tangent(index)) < 0.99999:
			var bend := road.curve(p, index)
			index = clampi(floori(bend.x) + 1, 1, road.points.size() - 1)
			t = bend.x - (index - 1)
			axis = road.tangent(index-1).lerp(road.tangent(index), t).normalized()
			offset = Vector2(bend.y, bend.z)
			distance = offset.length()
		var h := lerpf(road.levels[index-1], road.levels[index], t)
		var edge: float = distance - OpenRoad.WIDTH[road.kind] * 0.5
		if edge < edges[road.kind]:
			edges[road.kind] = edge
			sides[road.kind] = axis.cross(offset)
			stations[road.kind] = lerpf(road.along[index-1], road.along[index], t)
			owners[road.kind] = road
			if road.kind == OpenRoad.Kind.TRUNK: edges.a = axis.cross(offset)
			if road.kind == OpenRoad.Kind.DIRT: rut = axis.cross(offset)
		var w := 1.0 - smoothstep(0.0, 6.0, edge)
		sum += w * h
		weight += w
		if distance < best:
			second = best
			best = distance
			level = h
			tangent = axis
			found = road
			station = lerpf(road.along[index-1], road.along[index], t)
		else:
			second = minf(second, distance)
	if found == null: return WorldField.NO_ROAD
	if weight > 0.0: level = sum / weight
	var span := found.crossing_at(station)
	var inset := 0.0
	if not span.is_empty():
		inset = minf(station - found.along[span.first], found.along[span.last] - station)
	var trace := 1.0
	if found.broken_start and station < RelayGrounds.COURT:
		# Signed distance past the end, including the round segment cap.
		# Wear breaks the edge up identically for the mesh and tyre probes.
		var depth := (p - found.points[0]).dot(tangent) + 3.0 * field.wear.get_noise_2dv(p)
		trace = smoothstep(-4.0, 8.0, depth)
		edges[found.kind] = maxf(edges[found.kind], OpenRoad.SHOULDER - depth)
	if found.use == OpenRoad.Use.TRAIL:
		trace = 1.0 - smoothstep(0.35, 1.0, station / found.along[-1])
	var wear := 0.0
	if found.kind == OpenRoad.Kind.DIRT and best < 3.5:
		var margin := minf(station, found.along[-1] - station)
		for crossing in found.crossings:
			margin = minf(margin, maxf(found.along[crossing.first] - station, station - found.along[crossing.last]))
		wear = smoothstep(9.0, 21.0, margin) * smoothstep(8.0, 16.0, second)
	# What the ground material draws: the top surface, held for a lattice cell past its
	# edge so no triangle of that surface mixes the metres of two roads.
	var top := found.kind
	for kind: int in [OpenRoad.Kind.COUNTY, OpenRoad.Kind.TRUNK]:
		if edges[kind] < PAINT_REACH: top = kind as OpenRoad.Kind
	var paint := {"kind": top, "side": sides[top], "station": stations[top], "decay": 0.0}
	if edges[top] < PAINT_REACH: paint.decay = RoadWear.decay(regions.world_seed, owners[top], paint.station)
	return {"trace": trace, "wear": wear * trace, "paint": paint, "station": station, "other_distance": second, "crossing": span.get("kind", OpenRoad.Crossing.NONE), "inset": inset, "distance": best, "width": OpenRoad.WIDTH[found.kind], "height": level,
		"kind": found.kind, "id": found.id, "direction": tangent, "edges": edges, "rut": rut}

## The road a `nearest()` result near this point refers to.
func road_named(p: Vector2, id: String) -> OpenRoad:
	for run: Array in _segments(Vector2i((p / BUCKET).floor())):
		if run[0].id == id: return run[0]
	return null

func roads_in(bounds: Rect2) -> Array[OpenRoad]:
	var result: Array[OpenRoad] = []
	for key in _keys(bounds):
		for road in roads(key):
			if road.bounds.intersects(bounds, true): result.append(road)
	return result

func near_road(p: Vector2, radius: float) -> bool:
	var rect := Rect2(p, Vector2.ZERO).grow(radius)
	for key in _keys(rect):
		for road in roads(key):
			if not road.bounds.intersects(rect, true): continue
			for q in road.points:
				if p.distance_to(q) <= radius + OpenRoad.STEP: return true
	return false
