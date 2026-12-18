extends RefCounted
class_name SignalSurvey
## Passive scans suggest directions. Only the operator can log a bearing.
const RANGE := 2000.0
const CHANNELS := 12
const MIN_BASELINE := 28.0
const MIN_CROSS := 0.12
const FIX_RADIUS := 100.0
const FINAL_RADIUS := 20.0
const OVERLOAD := 1.35
const TRAIL_LIMIT := 2048
var azimuth := 225.0
var width := 60.0
var gain := 50.0
var channel := 0
var trail: Array[Vector2] = []
var paved: Array[bool] = []
var fixes := {}
var marks: Array[Vector2] = []
var _regions := {}
var _candidate := {}
var _settings := []

func record_position(origin: Vector2, road: bool) -> void:
	if not trail.is_empty() and origin.distance_squared_to(trail.back()) < 36.0: return
	trail.append(origin)
	paved.append(road)
	if trail.size() > TRAIL_LIMIT:
		trail.pop_front()
		paved.pop_front()

func mark(point: Vector2, margin: float) -> void:
	for old in marks:
		if old.distance_to(point) < margin:
			marks.erase(old)
			return
	marks.append(point)

# The triangle encloses the entire angular bin out to the receiver's range.
# Its far edge is tangent to the range circle, so an edge hit is never cut off.
static func wedge(origin: Vector2, angle: float, spread: float) -> PackedVector2Array:
	var length := RANGE / cos(spread)
	return PackedVector2Array([origin, origin + Vector2.UP.rotated(angle - spread) * length,
		origin + Vector2.UP.rotated(angle + spread) * length])

func _tuning() -> Array:
	return [channel, azimuth, width, gain]

func log_bearing() -> bool:
	# Reject an old sample during the short delay between tuning and reception.
	if _candidate.is_empty() or _settings != _tuning(): return false
	var id: String = _candidate.id
	var ray: Dictionary = _candidate.ray
	var origin: Vector2 = _candidate.origin
	var area := wedge(origin, ray.angle, ray.spread)
	var previous: Dictionary = _regions.get(id, {})
	if not previous.is_empty():
		var overlap := Geometry2D.intersect_polygons(previous.area, area)
		if overlap.is_empty(): return false
		area = overlap[0]
	var center := Vector2.ZERO
	for vertex in area: center += vertex
	center /= area.size()
	var radius := 0.0
	for vertex in area: radius = maxf(radius, vertex.distance_to(center))
	var stations: PackedVector2Array = previous.get("stations", PackedVector2Array())
	stations.append(origin)
	_regions[id] = {"area": area, "band": channel, "stations": stations,
		"first_angle": previous.get("first_angle", ray.angle), "radius": radius}
	if stations.size() > 1 and radius <= FIX_RADIUS and (not fixes.has(id) or radius < fixes[id].radius):
		fixes[id] = {"point": center, "radius": radius, "stamp": _candidate.stamp, "visited": false}
		if radius <= FINAL_RADIUS: _regions.erase(id)
	_candidate = {}
	return true

func _prepare(ids: Array, rays: Array, origin: Vector2, stamp: String) -> String:
	_candidate = {}
	_settings = _tuning()
	if channel == 0: return "Select a channel in the spectrum"
	if rays.is_empty(): return "No signal. Turn or raise gain"
	if rays.size() > 1: return "Multiple signals. Narrow sector"
	var ray: Dictionary = rays[0]
	var id: String = ids[0]
	if fixes.has(id) and not _regions.has(id): return "Located. Choose another channel"
	if ray.overload: return "Overload. Reduce gain"
	if _regions.has(id):
		var region: Dictionary = _regions[id]
		for station in region.stations:
			if origin.distance_to(station) < MIN_BASELINE:
				if fixes.has(id): return "Estimate ±%d m. Move to refine" % ceili(fixes[id].radius)
				return "Logged. Move across the bearing"
		if region.stations.size() == 1 and absf(sin(ray.angle - region.first_angle)) < MIN_CROSS:
			return "Poor angle. Move sideways"
	_candidate = {"id": id, "origin": origin, "stamp": stamp, "ray": ray}
	if fixes.has(id): return "Refine estimate ±%d m" % ceili(fixes[id].radius)
	return "Record a cross bearing" if _regions.has(id) else "Record the first bearing"

func sample(sources: Array, origin: Vector2, heading: float, stamp: String) -> Dictionary:
	var rays := []
	var ids := []
	var spectrum := PackedFloat32Array()
	spectrum.resize(CHANNELS)
	# A high gain setting amplifies the noise floor and widens the bearing bin.
	var noise := clampf((gain - 70.0) / 30.0, 0, 1)
	var bin_count := roundi(180.0 / (width / 30.0 + 3.0 * noise))
	var spread := PI / bin_count
	var wide_floor := 0.52 + noise * 0.12
	var tuned_floor := 0.32 + noise * 0.12
	for source in sources:
		var offset: Vector2 = source.point - origin
		var distance := offset.length()
		if distance > RANGE: continue
		var id: String = source.id
		if source.has("site") and source.site.distance_to(origin) <= 0.0:
			fixes[id] = {"point": source.point, "radius": 0.0, "stamp": stamp, "visited": true}
			_regions.erase(id)
		var angle := Vector2.UP.angle_to(offset)
		var error := absf(angle_difference(deg_to_rad(azimuth), angle))
		var half := deg_to_rad(width) * 0.5
		if error > half: continue
		var band: int = source.band
		var strength := (1.0 - distance / (RANGE * 1.2)) * (1.0 - 0.35 * error / half)
		var level := strength * (0.35 + gain / 65.0)
		spectrum[band - 1] = maxf(spectrum[band - 1], level)
		if channel != 0 and channel != band: continue
		if level < (wide_floor if channel == 0 else tuned_floor): continue
		ids.append(id)
		rays.append({"angle": snappedf(angle, spread * 2.0), "spread": spread,
			"level": level, "overload": level > OVERLOAD, "band": band,
			"fix": fixes[id].point if fixes.has(id) else Vector2.INF})
	var hint := _prepare(ids, rays, origin, stamp)
	# Untuned bars retain wide sensitivity while the selected channel gets a lower floor.
	var weak := PackedInt32Array()
	for i in CHANNELS:
		var threshold := tuned_floor if channel == i + 1 else wide_floor
		if spectrum[i] > 0 and spectrum[i] < threshold: weak.append(i + 1)
	if channel in weak: hint = "Weak signal. Turn or raise gain"
	elif channel == 0 and not weak.is_empty(): hint = "Select a channel to tune"
	var regions := []
	for id in _regions:
		if fixes.has(id): continue
		var region: Dictionary = _regions[id]
		if channel != 0 and region.band != channel: continue
		regions.append({"band": region.band, "area": region.area.duplicate(),
			"count": region.stations.size(), "radius": region.radius})
	return {"origin": origin, "heading": heading, "stamp": stamp, "azimuth": azimuth,
		"width": width, "gain": gain, "channel": channel, "rays": rays, "spectrum": spectrum, "weak": weak,
		"hint": hint, "can_log": not _candidate.is_empty(), "regions": regions,
		"trail": trail.duplicate(), "paved": paved.duplicate(), "marks": marks.duplicate(),
		"fixes": fixes.values().duplicate(true)}
