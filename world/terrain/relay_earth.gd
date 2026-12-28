extends RefCounted
class_name RelayEarth
## The ground around one relay station. Planning sees a level yard and a level
## corridor to the outpost, so roads and lots keep a guaranteed grade. The final
## ground levels only what needs it and returns the rest to the seed's own hills.

## The planner's level yard has faded out this far from its edge.
const REACH := 155.0
const LIMIT := 11.0 ## Most the ground may leave the planner's height by.
const SLOPE := 0.5 ## Steepest way up from anything that has to stay level.
const WALL := 7.0 ## Level strip along the walls, where rubble and drifts lie.
const OPEN := 3.0 ## Level strip around the court, drive and road end.
const ROAD := 8.0
const LANE := 6.0 ## Half width of the way in that follows the walk's profile.
const LANE_FADE := 25.0
const LANE_SLOPE := 0.17 ## The RV climbs this in first gear from a standstill off the road.
const KNOT := 4.0
const CRESTS := Vector2(2.3, 3.4) ## Rises across the walk, above a standing eye and the RV's windscreen.
const HOLLOWS := Vector2(0.6, 1.6)
const SPACING := Vector2(38.0, 54.0) ## Between one crest and the next.

var _grounds: RelayGrounds
var _region: RegionPlanner.Region
var _link: OpenRoad
var _sites: Array[SitePlan] = []
var _profile := PackedFloat32Array() ## Metres above the yard's grade, every KNOT along the walk.
var _axis: Vector2
var _length := 0.0
var _skew := 0.0
var _lane := LANE
var _fade := LANE_FADE

func _init(field: WorldField, region: RegionPlanner.Region) -> void:
	_region = region
	_grounds = field.grounds(field.locations.relay(region))
	var site := _grounds.site
	for road in field.locations.network(region.key).local:
		if road.id.begins_with(site.id): _link = road
	for other in field.locations.plan(region.key):
		if other.id != site.id: _sites.append(other)
	if site.walk > 0.0: _fold(site)
	if not _grounds.front.runs.is_empty():
		_fade += RelayFront.LANE - LANE
		_lane = RelayFront.LANE

## Seeded rises and hollows across the walk. Every rise hides what lies behind
## it, and the limited slope keeps the way open on foot and to the RV.
func _fold(site: SitePlan) -> void:
	_length = site.door_court.distance_to(site.connection)
	_axis = site.door_court.direction_to(site.connection)
	var rng := site.rng("walk_earth", 1)
	_skew = rng.randf_range(-0.3, 0.3)
	_profile = _rises(_length, rng)

## The walk's profile on its own, for what is placed before the ground is made.
static func walk_profile(site: SitePlan) -> PackedFloat32Array:
	var rng := site.rng("walk_earth", 1)
	rng.randf_range(-0.3, 0.3) # The skew comes first.
	return _rises(site.door_court.distance_to(site.connection), rng)

static func _rises(length: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var profile := PackedFloat32Array()
	var first := RelayGrounds.COURT + OPEN
	var last := length - ROAD - KNOT
	profile.resize(maxi(2, ceili(length / KNOT) + 1))
	if last - first < KNOT * 4.0: return profile
	var count := maxi(1, roundi((last - first) / rng.randf_range(SPACING.x, SPACING.y)))
	var turns: Array[Vector2] = [Vector2(first, 0.0)]
	var width := (last - first) / count
	for i in count:
		if i > 0: turns.append(Vector2(first + width * i, -rng.randf_range(HOLLOWS.x, HOLLOWS.y)))
		turns.append(Vector2(first + width * (i + rng.randf_range(0.4, 0.6)), rng.randf_range(CRESTS.x, CRESTS.y)))
	turns.append(Vector2(last, 0.0))
	var step := length / (profile.size() - 1)
	for i in profile.size():
		var s := i * step
		for j in range(1, turns.size()):
			if s < turns[j - 1].x or s > turns[j].x: continue
			profile[i] = lerpf(turns[j - 1].y, turns[j].y, smoothstep(turns[j - 1].x, turns[j].x, s))
	# Smoothstep is half again as steep as its chord.
	for i in range(1, profile.size()): profile[i] = clampf(profile[i], profile[i-1] - step * LANE_SLOPE, profile[i-1] + step * LANE_SLOPE)
	for i in range(profile.size() - 2, -1, -1): profile[i] = clampf(profile[i], profile[i+1] - step * LANE_SLOPE, profile[i+1] + step * LANE_SLOPE)
	return profile

## Metres above the yard's grade on the way in, at its middle.
func rise(along: float) -> float:
	return read(_profile, along / _length) if not _profile.is_empty() else 0.0

static func read(profile: PackedFloat32Array, fraction: float) -> float:
	var at := clampf(fraction, 0.0, 1.0) * (profile.size() - 1)
	var i := mini(floori(at), profile.size() - 2)
	return lerpf(profile[i], profile[i + 1], at - i)

## How far the ground may leave the planner's height, from what stays level nearby.
func room(p: Vector2) -> float:
	var at := _grounds.local(p)
	var free := minf(_grounds.wall(at) - WALL, minf(_grounds.paving(at), _grounds.turnaround(p)) - OPEN)
	free = minf(free, p.distance_to(_region.outpost) - RegionPlanner.OUTPOST_RADIUS)
	for site in _sites:
		if free <= 0.0: return 0.0
		free = minf(free, site.distance_to(p) - SitePlan.FADE)
	if _link != null: free = minf(free, p.distance_to(Geometry2D.get_closest_point_to_segment(p, _link.points[0], _link.points[-1])) - ROAD)
	return clampf(free * SLOPE, 0.0, LIMIT)

## Metres to add to the planner's height. `road` is the nearest road's distance,
## `feature` that of the nearest pond or field.
func offset(p: Vector2, sample: Dictionary, road: float, feature: float) -> float:
	if sample.clearance >= REACH: return 0.0
	var open := minf(room(p), maxf(0.0, feature) * SLOPE)
	if open <= 0.0: return 0.0
	var limit := maxf(0.001, open * smoothstep(ROAD, SitePlanner.RANGE, road))
	var height: float = sample.height
	var wanted: float = sample.natural - height
	var site := _grounds.site
	if site.walk > 0.0:
		var side := site.walk_distance(p)
		if side < _fade:
			var delta := p - site.door_court
			var along := delta.dot(_axis) + _skew * delta.dot(_axis.orthogonal())
			# The lane keeps its own gentle ends; the road only has to stay level itself.
			var lane := minf(open, maxf(0.0, road - ROAD) * SLOPE)
			var way := clampf(_region.grade + rise(along) - height, -lane, lane)
			wanted = lerpf(way, limit * tanh(wanted / limit), smoothstep(_lane, _fade, side))
			return maxf(wanted, minf(0.0, WorldField.RIVER_LEVEL + 2.5 - height))
	return maxf(limit * tanh(wanted / limit), minf(0.0, WorldField.RIVER_LEVEL + 2.5 - height))
