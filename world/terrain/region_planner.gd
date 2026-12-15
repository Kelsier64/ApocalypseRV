extends RefCounted
class_name RegionPlanner
## Region and chunk keys both increase east and north. Geometry uses world XZ.
## One seeded lot per group is reserved before rolling optional road access.
enum Access { WILDERNESS, LOCAL, TRUNK }
const ACCESS_NAMES := ["Wilderness", "Local", "Trunk"]
const CACHE_LIMIT := 64
const RELAY_RADIUS := 90.0
const OUTPOST_RADIUS := 48.0
const CORRIDOR_RADIUS := 20.0
const OPENING_RADIUS := 94.0
const BLEND := 0.20

class Region:
	var key: Vector2i
	var kind: int
	var access: Access
	var relay := false
	var station: Vector2
	var outpost: Vector2
	var grade: float

	## Signed distance to either yard or the straight fallback alignment.
	func clearance(point: Vector2) -> float:
		if key == Vector2i.ZERO: return point.length() - OPENING_RADIUS
		if not relay: return INF
		var road := Geometry2D.get_closest_point_to_segment(point, station, outpost)
		return minf(point.distance_to(road) - CORRIDOR_RADIUS, minf(
			point.distance_to(station) - RELAY_RADIUS, point.distance_to(outpost) - OUTPOST_RADIUS))

## Up to four landforms meet. Use the same weights for relief, soil and plants.
class Blend:
	var kinds: Vector4i
	var weights: Vector4

	func amount(values: Variant) -> float:
		return (values[kinds.x] * weights.x + values[kinds.y] * weights.y
			+ values[kinds.z] * weights.z + values[kinds.w] * weights.w)

	func tint() -> Color:
		var colors := TerrainLandforms.COLORS_V14
		return (colors[kinds.x] * weights.x + colors[kinds.y] * weights.y
			+ colors[kinds.z] * weights.z + colors[kinds.w] * weights.w)

	func pick(roll: float) -> int:
		for i in 3:
			roll -= weights[i]
			if roll < 0.0: return kinds[i]
		return kinds.w

var profile: OpenWorldProfile
var world_seed: int
var cache: Dictionary[Vector2i, Region] = {}
var peak_count := 0
var misses := 0
var _warp := FastNoiseLite.new()

func _init(value: int, settings: OpenWorldProfile) -> void:
	world_seed = value
	profile = settings
	_warp.seed = rng(Vector2i.ZERO, "boundary").randi()
	_warp.frequency = 0.002
	_warp.fractal_octaves = 2

func rng(key: Vector2i, domain: String) -> RandomNumberGenerator:
	var random := RandomNumberGenerator.new()
	random.seed = ("open:1:%s:%d:%d:%d" % [domain, world_seed, key.x, key.y]).hash()
	return random

func at(point: Vector2) -> Vector2i:
	return Vector2i(floori(point.x / profile.region_size + 0.5), floori(-point.y / profile.region_size + 0.5))

func center(key: Vector2i) -> Vector2:
	return Vector2(key.x, -key.y) * profile.region_size

func relay_key(key: Vector2i) -> Vector2i:
	var side := profile.relay_group_side
	var start := key - Vector2i(posmod(key.x, side), posmod(key.y, side))
	# In the origin group the first cell belongs to the opening shelter.
	var slot := rng(start, "relay").randi_range(1 if start == Vector2i.ZERO else 0, side * side - 1)
	return start + Vector2i(slot % side, floori(float(slot) / side))

func plan(key: Vector2i) -> Region:
	if cache.has(key): return cache[key]
	var region := Region.new()
	region.key = key
	region.relay = relay_key(key) == key
	var random := rng(key, "landform")
	region.kind = 0 if key == Vector2i.ZERO else random.randi_range(0, TerrainLandforms.KINDS.size() - 1)
	var roads := rng(key, "access")
	if key == Vector2i.ZERO:
		region.access = Access.TRUNK
	elif not region.relay and roads.randf() < profile.wilderness_share:
		region.access = Access.WILDERNESS
	else:
		region.access = Access.TRUNK if roads.randf() < profile.trunk_share else Access.LOCAL
	if region.relay:
		var lots := rng(key, "yards")
		var direction := Vector2.from_angle(lots.randf_range(-PI, PI))
		var half := direction * lots.randf_range(130, 200)
		var midpoint := center(key) + Vector2(lots.randf_range(-72, 72), lots.randf_range(-72, 72))
		region.station = midpoint - half
		region.outpost = midpoint + half
		region.grade = lots.randf_range(3, 11)
	# The most distant yard edge is <= 72 + 200 + 90 m on each axis.
	# Even the smallest region contains all grading and drainage falloff.
	if cache.size() >= CACHE_LIMIT: cache.erase(cache.keys()[0])
	cache[key] = region
	peak_count = maxi(peak_count, cache.size())
	misses += 1
	return region

func blend(point: Vector2) -> Blend:
	var result := Blend.new()
	var warp := Vector2(_warp.get_noise_2d(point.x, point.y), _warp.get_noise_2d(-point.y, point.x))
	var pos := Vector2(point.x, -point.y) / profile.region_size + warp * 0.115
	var first := Vector2i(pos.floor())
	var u := smoothstep(0.5 - BLEND, 0.5 + BLEND, pos.x - first.x)
	var v := smoothstep(0.5 - BLEND, 0.5 + BLEND, pos.y - first.y)
	var second := first + Vector2i.ONE
	if u == 0: second.x = first.x
	if u == 1: first.x = second.x
	if v == 0: second.y = first.y
	if v == 1: first.y = second.y
	result.kinds = Vector4i(plan(first).kind, plan(Vector2i(second.x, first.y)).kind,
		plan(Vector2i(first.x, second.y)).kind, plan(second).kind)
	result.weights = Vector4((1-u) * (1-v), u * (1-v), (1-u) * v, u * v)
	return result
