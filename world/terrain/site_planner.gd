extends RefCounted
class_name SitePlanner
## Resolve a bounded set of raw candidates, never a neighbour's winners.
## Each worker owns these caches. The field owns this planner.
const Role := PoiDefinition.Role
const Access := PoiDefinition.Access
const VERSIONS := {"location": 1, "count": 1, "role": 1, "terrain": 1, "definition": 1, "access": 1}
const LIMIT := 48
const REACH := 120.0 # root to furthest corner including grading
var _owner: WeakRef
var field: OpenWorldField:
	get: return _owner.get_ref()
var regions: RegionPlanner
var profile: OpenWorldProfile
var _raw: Dictionary[Vector2i, Array] = {}
var _resolved: Dictionary[Vector2i, Array] = {}
var _tiles: Dictionary[Vector2i, Array] = {}
var _relays: Dictionary[Vector2i, SitePlan] = {}
var peak_reads := 0
var peak_ring := 0

func _init(world: OpenWorldField) -> void:
	_owner = weakref(world)
	profile = world.profile
	regions = world.regions

## Copy cache indices only, before scheduling a worker or after joining it.
## Values are immutable after publication. Never share mutable dictionaries.
func reuse(other: SitePlanner) -> void:
	for layer in [[_raw, other._raw], [_resolved, other._resolved]]:
		for key: Vector2i in layer[1]:
			if layer[0].has(key): continue
			if layer[0].size() >= LIMIT: layer[0].erase(layer[0].keys()[0])
			layer[0][key] = layer[1][key]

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
	_relays[region.key] = result
	return result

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
		var sample := field.terrain(p)
		if sample.clearance < 24 or sample.valley < 88: continue
		var terrain: int = sample.mix.pick(_rng(id, "terrain").randf())
		var data := _pick(id, role, modes, region, TerrainLandforms.KINDS[terrain])
		if data == null: continue
		var allowed := data.access_modes & modes
		if allowed == (Access.ROADSIDE | Access.SPUR):
			allowed = Access.ROADSIDE if _rng(id, "access").randf() < 0.65 else Access.SPUR
		var site := SitePlan.new(regions.world_seed, id, data, allowed, p, front, sample.height)
		if suitable(site): return site
	return null

func _candidates(key: Vector2i) -> Array[SitePlan]:
	if _raw.has(key): return _raw[key]
	var region := regions.plan(key)
	var result: Array[SitePlan] = []
	if key == Vector2i.ZERO: result.append(field.opening.plan)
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

func plan(key: Vector2i) -> Array[SitePlan]:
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
	_resolved[key] = result
	return result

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
