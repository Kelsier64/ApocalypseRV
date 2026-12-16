extends RefCounted
class_name SignalSurvey
## One survey per receiver. Only measured bearings and fixes reach the tablet.
const RANGE := 2000.0
const CHANNELS := 12
const MIN_BASELINE := 28.0
const MIN_CROSS := 0.12
const TRAIL_LIMIT := 2048
var azimuth := 225.0
var width := 60.0
var gain := 50.0
var channel := 0
var trail: Array[Vector2] = []
var paved: Array[bool] = []
var fixes := {}
var marks: Array[Vector2] = []
var _first := {}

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

func _measure(id: String, origin: Vector2, ray: Vector2, stamp: String) -> void:
	if not _first.has(id):
		_first[id] = [origin, ray]
		return
	var start: Vector2 = _first[id][0]
	var previous: Vector2 = _first[id][1]
	var base := origin - start
	var cross := previous.cross(ray)
	if base.length() < MIN_BASELINE or absf(cross) < MIN_CROSS: return
	var along := base.cross(ray) / cross
	if along < 0.0 or base.cross(previous) / cross < 0.0: return
	var estimate := start + previous * along
	if estimate.distance_to(origin) <= RANGE:
		fixes[id] = {"point": estimate.snapped(Vector2(8, 8)), "stamp": stamp, "visited": false}

func sample(sources: Array, origin: Vector2, heading: float, stamp: String) -> Dictionary:
	var rays := []
	var spectrum := PackedFloat32Array()
	spectrum.resize(CHANNELS)
	for source in sources:
		var offset: Vector2 = source.point - origin
		var distance := offset.length()
		if distance > RANGE: continue
		var id: String = source.id
		if source.has("site") and source.site.distance_to(origin) <= 0.0:
			fixes[id] = {"point": source.point, "stamp": stamp, "visited": true}
		var angle := Vector2.UP.angle_to(offset)
		var error := absf(angle_difference(deg_to_rad(azimuth), angle))
		var half := deg_to_rad(width * 0.5)
		if error > half: continue
		var band: int = source.band
		var strength := (1.0 - distance / (RANGE * 1.2)) * (1.0 - 0.35 * error / half)
		var level := strength * (0.35 + gain / 65.0)
		spectrum[band - 1] = maxf(spectrum[band - 1], level)
		if channel != 0 and channel != band: continue
		if level < (0.52 if channel == 0 else 0.32): continue
		var ray := offset.normalized()
		if not fixes.has(id):
			_measure(id, origin, ray, stamp)
		elif not fixes[id].visited:
			fixes[id].stamp = stamp
		rays.append({"angle": angle, "level": level, "band": band,
			"fix": fixes[id].point if fixes.has(id) else Vector2.INF})
	return {"origin": origin, "heading": heading, "stamp": stamp, "azimuth": azimuth,
		"width": width, "gain": gain, "channel": channel, "rays": rays, "spectrum": spectrum,
		"trail": trail.duplicate(), "paved": paved.duplicate(), "marks": marks.duplicate(),
		"fixes": fixes.values().duplicate(true)}
