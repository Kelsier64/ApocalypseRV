extends RefCounted
class_name OpenRoad
## Centreline samples in world XZ. Heights are fitted after horizontal routing.
enum Kind { TRUNK, COUNTY, DIRT }
enum Use { ACCESS, SHORTCUT, LOOP, TRAIL }
enum Contact { NONE, ASPHALT, GRAVEL, DIRT }
enum Crossing { NONE, CUT, FORD, CULVERT, BRIDGE }
const WIDTH := [9.0, 7.0, 5.5]
const RADIUS := [28.0, 19.0, 13.0]
const GRADE := [0.075, 0.105, 0.14]
const SHOULDER := 1.8
const FADE := 16.0
const STEP := 8.0
const BROKEN_TRACE := 0.25
var use := Use.ACCESS
var broken_start := false
var id: String
var kind: Kind
var points := PackedVector2Array()
var levels := PackedFloat32Array()
var along := PackedFloat32Array()
var bounds: Rect2
var _tangents := PackedVector2Array()
## Both indices are inclusive. Only structural spans open the ground below.
var crossings: Array[Dictionary] = []

func clear_of_crossings(s: float, margin: float) -> bool:
	for span in crossings:
		if s >= along[span.first] - margin and s <= along[span.last] + margin: return false
	return true

func crossing_at(s: float) -> Dictionary:
	for span in crossings:
		if s >= along[span.first] and s <= along[span.last]: return span
	return {}

func pose_at(s: float) -> Transform3D:
	var i := clampi(along.bsearch(s), 1, along.size()-1)
	var t := inverse_lerp(along[i-1], along[i], s)
	return frame(i-1).interpolate_with(frame(i), t)

func frame(i: int) -> Transform3D:
	var tangent := points[maxi(0, i-1)].direction_to(points[mini(i+1, points.size()-1)])
	return Transform3D(Basis.looking_at(Vector3(tangent.x, 0, tangent.y)), Vector3(points[i].x, levels[i], points[i].y))

## Direction at a point, on the circle through it and its neighbours.
func tangent(i: int) -> Vector2:
	if _tangents.size() != points.size():
		var found := PackedVector2Array()
		for j in points.size():
			var back := points[maxi(j - 1, 0)]
			var ahead := points[mini(j + 1, points.size() - 1)]
			var way := back.direction_to(points[j]) * points[j].distance_to(ahead) + points[j].direction_to(ahead) * back.distance_to(points[j])
			found.append(way.normalized() if way != Vector2.ZERO else back.direction_to(ahead))
		_tangents = found
	return _tangents[i]

## Where p lies against the curve through the points, starting from its nearest
## chord i. Returns the position along the points, then the offset from the curve.
## Without the curve a bend shows every point as a corner.
func curve(p: Vector2, i: int) -> Vector3:
	var t := 0.0
	for attempt in 2:
		var chord := points[i] - points[i-1]
		var from := p - points[i-1]
		var turn := tangent(i) - tangent(i-1)
		t = from.dot(chord) / chord.length_squared()
		for step in 2:
			var rest := from - chord * t
			var way := tangent(i-1) + turn * t
			# Inside a tight bend the normals meet; keep the step finite there.
			t -= rest.dot(way) / minf(rest.dot(turn) - chord.dot(way), -0.2 * chord.length())
		if attempt == 1: break
		if t < 0.0 and i > 1: i -= 1
		elif t > 1.0 and i < points.size() - 1: i += 1
		else: break
	t = clampf(t, 0.0, 1.0)
	var reach := points[i-1].distance_to(points[i])
	var at := points[i-1].cubic_interpolate(points[i], points[i] - tangent(i-1) * reach * 2.0, points[i-1] + tangent(i) * reach * 2.0, t)
	var offset := p - at
	return Vector3(i - 1 + t, offset.x, offset.y)

## Follow the natural bed for shallow reaches. Reserve a continuous opening
## under raised crossings, with at least two approach samples at either end.
func _crossings(raw: PackedFloat32Array, valleys: PackedFloat32Array) -> bool:
	var water := WorldField.RIVER_LEVEL
	var i := 0
	while i < raw.size():
		if raw[i] >= water:
			if i > 0 and i+1 < raw.size() and valleys[i] < 7.0 and valleys[i-1] > valleys[i] and valleys[i+1] >= valleys[i] and raw[i] < water + 1.5:
				crossings.append({"kind": Crossing.CUT, "first": i-1, "last": i+1})
			i += 1
			continue
		var start := i
		var bed := raw[i]
		var lift := 0.0
		while i < raw.size() and raw[i] < water:
			bed = minf(bed, raw[i])
			lift = maxf(lift, levels[i] - water)
			i += 1
		var mid := (start + i - 1) >> 1
		if start < 3 or i > raw.size() - 3: return false
		var type := Crossing.CULVERT
		var a := mid - 2
		var b := mid + 2
		if bed > water - WorldField.FORD_DEPTH and lift < 1.4:
			type = Crossing.FORD
			a = start - 1
			b = i
		elif bed < water - 1.75 or lift > 4.5 or along[i] - along[start] > 52.0:
			type = Crossing.BRIDGE
			a = start - 2
			b = i + 1
		if not clear_of_crossings(along[a], 6.0): return false
		crossings.append({"kind": type, "first": a, "last": b})
		if type == Crossing.FORD:
			for j in range(start, i):
				levels[j] = maxf(raw[j], water - WorldField.FORD_DEPTH * 0.65)
		else:
			var floor_y := water + (2.8 if type == Crossing.BRIDGE else 1.25)
			for j in range(a, b+1): levels[j] = maxf(levels[j], floor_y)
	return true

## Same layer order as the ground material at a junction.
static func contact(road: Dictionary, y: float) -> Contact:
	if not road.has("edges"): return Contact.NONE
	var tolerance := 0.5 if road.get("crossing", Crossing.NONE) >= Crossing.CULVERT else 1.5
	if absf(y - road.height) >= tolerance: return Contact.NONE
	var edges: Color = road.edges
	if edges.r <= 0: return Contact.ASPHALT
	if edges.g <= 0: return Contact.GRAVEL
	if road.get("trace", 1.0) < BROKEN_TRACE: return Contact.NONE
	if edges.b <= 0: return Contact.DIRT
	if minf(edges.r, minf(edges.g, edges.b)) <= SHOULDER: return Contact.GRAVEL
	return Contact.NONE

func _init(identity: String, tier: Kind) -> void:
	id = identity
	kind = tier

func _append(p: Vector2) -> void:
	if points.is_empty():
		bounds = Rect2(p, Vector2.ZERO)
		along.append(0.0)
	else:
		var length := points[-1].distance_to(p)
		if length < 0.01: return
		bounds = bounds.expand(p)
		along.append(along[-1] + length)
	points.append(p)

func line(a: Vector2, b: Vector2) -> void:
	var n := maxi(1, ceili(a.distance_to(b) / STEP))
	for i in n: _append(a.lerp(b, float(i) / n))
	_append(b)

## Quadratic B-spline spans meet on the tangent halfway between controls.
func smooth(path: PackedVector2Array) -> void:
	line(path[0], path[0].lerp(path[1], 0.5))
	for i in range(1, path.size() - 1):
		var p := path[i]
		var a := p.lerp(path[i - 1], 0.5)
		var b := p.lerp(path[i + 1], 0.5)
		var count := ceili((a.distance_to(p) + p.distance_to(b)) / STEP)
		for j in range(1, count + 1):
			var t := float(j) / count
			_append(a.lerp(p, t).lerp(p.lerp(b, t), t))
	line(path[-1].lerp(path[-2], 0.5), path[-1])

## Fit the raw profile between fixed, level approaches. Two passes enforce
## the grade in both directions. Reject a deep cut or a long flooded reach
## instead of building a dam down the length of a valley.
func grade(world: WorldField, start: float, finish: float) -> bool:
	var limit: float = GRADE[kind]
	var total := along[-1]
	if absf(finish - start) > (total - 20.0) * limit: return false
	var valleys := PackedFloat32Array()
	var flooded := 0.0
	var raw := PackedFloat32Array()
	var protect := PackedFloat32Array()
	for i in points.size():
		var sample := world.terrain(points[i])
		var h: float = sample.height
		protect.append(maxf(0.0, sample.clearance - 6.0) * limit)
		if h < WorldField.RIVER_LEVEL:
			if i: flooded += along[i] - along[i-1]
			if flooded > 65.0: return false
		else:
			flooded = 0.0
		valleys.append(sample.valley)
		raw.append(h)
		levels.append(maxf(h, WorldField.RIVER_LEVEL + 0.8))
	for pass_index in 5:
		var previous := levels.duplicate()
		for i in range(1, levels.size() - 1):
			levels[i] = (previous[i-1] + previous[i] * 2.0 + previous[i+1]) * 0.25
	if not _crossings(raw, valleys): return false
	# Spread deck rises into the approaches before enforcing fixed endpoints.
	for span in crossings:
		if span.kind < Crossing.CULVERT: continue
		for i in range(span.first - 1, -1, -1):
			levels[i] = maxf(levels[i], levels[i+1] - (along[i+1] - along[i]) * limit)
		for i in range(span.last + 1, levels.size()):
			levels[i] = maxf(levels[i], levels[i-1] - (along[i] - along[i-1]) * limit)
	for i in levels.size():
		levels[i] = clampf(levels[i], raw[i] - protect[i], raw[i] + protect[i])
		var da := maxf(0, along[i] - 10.0) * limit
		var db := maxf(0, total - along[i] - 10.0) * limit
		levels[i] = clampf(levels[i], maxf(start - da, finish - db), minf(start + da, finish + db))
		if i > 0:
			var diff := (along[i] - along[i-1]) * limit
			levels[i] = clampf(levels[i], levels[i-1] - diff, levels[i-1] + diff)
	for i in range(levels.size() - 2, -1, -1):
		var diff := (along[i+1] - along[i]) * limit
		levels[i] = clampf(levels[i], levels[i+1] - diff, levels[i+1] + diff)
	for i in levels.size():
		if absf(levels[i] - raw[i]) > minf(protect[i] + 0.001, 10.0): return false
	for span in crossings:
		if span.kind == Crossing.CULVERT and levels[(span.first+span.last) >> 1] > WorldField.RIVER_LEVEL + 4.5:
			span.kind = Crossing.BRIDGE
		if span.kind == Crossing.FORD and levels[(span.first+span.last) >> 1] >= WorldField.RIVER_LEVEL: return false
		if span.kind < Crossing.CULVERT: continue
		for i in range(span.first, span.last+1):
			if levels[i] < WorldField.RIVER_LEVEL + 1.0: return false
	return true
