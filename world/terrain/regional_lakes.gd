extends RefCounted
class_name RegionalLakes
## A region can own one closed basin. Resolve it after the road and site plans,
## before local features. A complete shore fits inside the owner's region.
const LIMIT := 64
const BANK := 38.0
const ATTEMPTS := 8
const MIN_RADIUS := 83.0
const MAX_RADIUS := 158.0

class Lake:
	var center: Vector2
	var radius: float
	var aspect: float
	var angle: float
	var phase: float
	var level: float
	var reach: float

	## Signed metres from a warped elliptical shore. The two wave amplitudes
	## bound the farthest possible shore at 1.12 times the major radius.
	func shore(p: Vector2) -> float:
		var q := (p - center).rotated(angle)
		q.y /= aspect
		var a := q.angle()
		return q.length() - radius * (1.0 + 0.08 * sin(3.0 * a + phase) + 0.04 * sin(7.0 * a - phase))

	func apply(p: Vector2, sample: Dictionary) -> void:
		if p.distance_squared_to(center) >= reach * reach: return
		var d := shore(p)
		if d >= BANK: return
		# A shallow fringe gives way to a muddy drop. The outer rim stays
		# above the waterline even on the downhill side of a basin.
		var bed := level - 0.55 * smoothstep(0.0, 5.0, -d) - 4.0 * smoothstep(4.0, 14.0, -d)
		var rim := level + 1.3 * smoothstep(0.0, 10.0, d)
		sample.height = bed if d <= 0 else lerpf(rim, sample.height, smoothstep(10.0, BANK, d))
		sample.river_bank = maxf(sample.river_bank, 1.0 - smoothstep(0.0, 9.0, absf(d)))
		if d < 0.0:
			sample.water_height = level
			sample.lake_level = level
			sample.reserved = true
			sample.occupied = true

var _plans: Dictionary[Vector2i, Lake] = {}

func at(field: WorldField, p: Vector2) -> Lake:
	var key := field.regions.at(p)
	if _plans.has(key): return _plans[key]
	var lake := _plan(field, key)
	if _plans.size() >= LIMIT: _plans.erase(_plans.keys()[0])
	_plans[key] = lake
	return lake

func _plan(field: WorldField, key: Vector2i) -> Lake:
	if key == Vector2i.ZERO: return null
	var center := field.regions.center(key)
	var rng := field.regions.rng(key, "lake")
	var humidity := field.environment.humidity(center)
	if rng.randf() > lerpf(0.09, 0.68, humidity): return null
	for attempt in ATTEMPTS:
		var lake := Lake.new()
		lake.radius = rng.randf_range(MIN_RADIUS, MAX_RADIUS)
		lake.reach = lake.radius * 1.12 + BANK
		var limit := field.profile.region_size * 0.5 - lake.reach - SitePlanner.REACH - SitePlan.FADE
		lake.center = center + Vector2(rng.randf_range(-limit, limit), rng.randf_range(-limit, limit))
		var ground := field.terrain(lake.center)
		if ground.mix.dominant() not in [0, 2, 5] or ground.height > 12.0 or ground.valley < 100.0: continue
		if ground.clearance < lake.reach + 12.0 or field.environment.humidity(lake.center) < 0.32: continue
		if field.locations.near_road(lake.center, lake.reach + OpenRoad.FADE): continue
		var clear := true
		for site in field.locations.plan(key):
			if site.distance_to(lake.center) < lake.reach + SitePlan.FADE:
				clear = false
				break
		if not clear or not _lowland(field, lake): continue
		lake.level = clampf(ground.height - 1.25, 0.0, 8.0)
		lake.aspect = rng.randf_range(0.65, 0.92)
		lake.angle = rng.randf_range(0.0, TAU)
		lake.phase = rng.randf_range(0.0, TAU)
		return lake
	return null

## Reject the whole footprint on a channel or steep escarpment. Sample only
## raw terrain so routing, grade selection and neighbouring lakes cannot recurse.
func _lowland(field: WorldField, lake: Lake) -> bool:
	var n := ceili(lake.reach / 24.0)
	var low := INF
	var high := -INF
	for z in range(-n, n + 1):
		for x in range(-n, n + 1):
			var offset := Vector2(x, z) * (lake.reach / n)
			if offset.length() > lake.reach + 12.0: continue
			var ground := field.terrain(lake.center + offset)
			if ground.valley < 78.0 or is_finite(ground.water_height): return false
			low = minf(low, ground.height)
			high = maxf(high, ground.height)
			if high - low > 12.0: return false
	return true
