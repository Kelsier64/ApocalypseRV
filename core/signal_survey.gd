extends RefCounted
class_name SignalSurvey
## Passive scans fill the spectrum. Only the operator can log a bearing.
const RANGE := 2000.0 ## Reach of an ordinary site's carrier.
const BROADCAST_RANGE := 5000.0 ## Reach of a relay station on the air.
# Integer tuning ticks of 10 kHz keep lock boundaries exact across digit carries.
const MIN_FREQ := 10100
const MAX_FREQ := 11300
const COARSE := 10
const LOCK_TOLERANCE := 1
const BEARING_STEP := 5.0
const BINS := 1 + (MAX_FREQ - MIN_FREQ) / COARSE
const MIN_BASELINE := 28.0
const MIN_CROSS := 0.12
const FIX_RADIUS := 100.0
const FINAL_RADIUS := 20.0
const OVERLOAD := 1.35
const NEAR_STATION := 300.0 ## A relay station this close is heard without a lock or an aimed sector.
const Chart := preload("res://core/survey_chart.gd")
var azimuth := 225.0
var width := 60.0
var gain := 50.0
var frequency := 10450
## The signal the speaker stays on once heard, whatever the sector does.
var followed := ""
var _log := {}
var _log_count := 0
var chart := Chart.new()
var fixes := {}
var _regions := {}
var _candidate := {}
var _settings := []

# The triangle encloses the entire angular bin out to the carrier's range.
# Its far edge is tangent to the range circle, so an edge hit is never cut off.
static func wedge(origin: Vector2, angle: float, spread: float, reach := RANGE) -> PackedVector2Array:
	var length := reach / cos(spread)
	return PackedVector2Array([origin, origin + Vector2.UP.rotated(angle - spread) * length,
		origin + Vector2.UP.rotated(angle + spread) * length])

func _tuning() -> Array:
	return [frequency, azimuth, width, gain]

func log_bearing() -> bool:
	# A changed setting invalidates even a previously locked reading.
	if _candidate.is_empty() or _settings != _tuning(): return false
	var id: String = _candidate.id
	var ray: Dictionary = _candidate.ray
	var origin: Vector2 = _candidate.origin
	var area := wedge(origin, ray.angle, ray.spread, ray.range)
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
	frequency = ray.frequency
	_log_count += 1
	_log.erase(id)
	_log[id] = {"frequency": frequency, "angle": ray.angle, "spread": ray.spread, "count": stations.size()}
	_regions[id] = {"area": area, "frequency": frequency, "stations": stations,
		"first_angle": previous.get("first_angle", ray.angle), "radius": radius}
	if stations.size() > 1 and radius <= FIX_RADIUS and (not fixes.has(id) or radius < fixes[id].radius):
		fixes[id] = {"point": center, "radius": radius, "stamp": _candidate.stamp, "visited": false}
		if radius <= FINAL_RADIUS: _regions.erase(id)
	_candidate = {}
	return true

func _prepare(id: String, ray: Dictionary, origin: Vector2, stamp: String) -> String:
	if fixes.has(id) and not _regions.has(id): return "Located"
	if _regions.has(id):
		var region: Dictionary = _regions[id]
		for station in region.stations:
			if origin.distance_to(station) < MIN_BASELINE:
				if fixes.has(id): return "FIX ±%d m" % ceili(fixes[id].radius)
				return "Move RV to log"
		if region.stations.size() == 1 and absf(sin(ray.angle - region.first_angle)) < MIN_CROSS:
			return "Move sideways"
	_candidate = {"id": id, "origin": origin, "stamp": stamp, "ray": ray}
	return "LOCK %03d° ±%d°" % [posmod(roundi(rad_to_deg(ray.angle)), 360), ceili(rad_to_deg(ray.spread) - 0.00001)]

func _entries() -> Array:
	var entries := []
	for id in _log:
		var entry: Dictionary = _log[id].duplicate()
		entry.point = fixes[id].point if fixes.has(id) else Vector2.INF
		entries.append(entry)
	entries.reverse()
	return entries

# Coarse samples show the peak without exposing the precise carrier.
static func _peak(spectrum: PackedFloat32Array, carrier: int, level: float) -> void:
	var center := float(carrier - MIN_FREQ) / COARSE
	for i in range(maxi(0, floori(center) - 4), mini(BINS, ceili(center) + 5)):
		var d := i - center
		spectrum[i] = maxf(spectrum[i], level * exp(-0.45 * d * d))

func sample(sources: Array, origin: Vector2, heading: float, stamp: String) -> Dictionary:
	_candidate = {}
	_settings = _tuning()
	var spectrum := PackedFloat32Array()
	spectrum.resize(BINS)
	var noise := clampf((gain - 70.0) / 30.0, 0, 1)
	var spread := PI / roundi(180.0 / (width / 30.0 + 3.0 * noise))
	var threshold := 0.32 + noise * 0.12
	var half := deg_to_rad(width) * 0.5
	var rays := []
	var matches := 0
	var level := 0.0
	var quality := 0.0
	var tone := 0
	var heard := "" # The source whose carrier the tuning responds to most.
	var in_sector := false
	var hint := "SEARCH"
	var target := ""
	var ray := {}
	var near := ""
	var still_followed := false
	for source in sources:
		var offset: Vector2 = source.point - origin
		var distance := offset.length()
		var reach: float = source.get("range", RANGE)
		if distance > reach: continue
		var id: String = source.id
		if source.has("site") and source.site.distance_to(origin) <= 0.0:
			fixes[id] = {"point": source.point, "radius": 0.0, "stamp": stamp, "visited": true}
			_regions.erase(id)
		# Listening goes by range and tuning alone.
		if absi(int(source.frequency) - frequency) <= LOCK_TOLERANCE:
			if id == followed: still_followed = true
			if source.has("relay") and distance <= NEAR_STATION: near = id
		var angle := Vector2.UP.angle_to(offset)
		var error := absf(angle_difference(deg_to_rad(azimuth), angle))
		if error > half: continue
		var carrier: int = source.frequency
		var strength := (1.0 - distance / (reach * 1.2)) * (1.0 - 0.35 * error / half) * (0.35 + gain / 65.0)
		_peak(spectrum, carrier, strength)
		var gap := absi(carrier - frequency)
		var response := exp(-pow(float(gap) / COARSE, 2))
		in_sector = true
		if response * strength > level:
			level = response * strength
			quality = minf(0.91, response * minf(1.0, strength / threshold))
			tone = carrier % 2
			heard = id
			hint = "Fine tune" if gap <= 14 else "SEARCH"
			if gap <= 14 and strength < threshold: hint = "Weak · raise gain"
		if gap > LOCK_TOLERANCE or strength < threshold: continue
		matches += 1
		target = id
		ray = {"angle": snappedf(angle, spread * 2.0), "spread": spread,
			"level": strength, "frequency": carrier, "range": reach}
	if not in_sector: hint = "No signal"
	var locked: bool = matches == 1 and ray.level <= OVERLOAD
	if locked:
		level = ray.level
		tone = ray.frequency % 2
		heard = target
		quality = 1.0
		hint = _prepare(target, ray, origin, stamp)
		if not fixes.has(target) and (not _regions.has(target) or not _candidate.is_empty()):
			rays.append(ray)
	elif matches > 0:
		hint = "Narrow sector" if matches > 1 else "Reduce gain"
		quality *= 0.45
	# A signal already being heard wins over another on its frequency.
	if not still_followed: followed = near if not near.is_empty() else (heard if locked else "")
	var regions := []
	for bearing in chart.bearings:
		if bearing.frequency == frequency: regions.append(bearing)
	for id in _regions:
		if fixes.has(id): continue
		var region: Dictionary = _regions[id]
		if absi(region.frequency - frequency) > LOCK_TOLERANCE: continue
		regions.append({"area": region.area.duplicate(), "count": region.stations.size(), "radius": region.radius})
	var frame := {"origin": origin, "heading": heading, "stamp": stamp, "azimuth": azimuth,
		"width": width, "gain": gain, "frequency": frequency, "rays": rays, "spectrum": spectrum,
		"locked": locked, "quality": quality, "level": minf(1.0, level + 0.025), "tone": tone, "heard": heard, "followed": followed,
		"entries": _entries(), "log_count": _log_count,
		"hint": hint, "can_log": not _candidate.is_empty(), "regions": regions,
		"fixes": fixes.values().duplicate(true)}
	chart.publish(frame)
	return frame
