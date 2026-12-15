extends RefCounted
class_name OpenRoad
## Centreline samples in world XZ. Heights are fitted after horizontal routing.
enum Kind { TRUNK, COUNTY, DIRT }
enum Contact { NONE, ASPHALT, GRAVEL, DIRT }
const WIDTH := [9.0, 7.0, 5.5]
const RADIUS := [28.0, 19.0, 13.0]
const GRADE := [0.075, 0.105, 0.14]
const SHOULDER := 1.8
const FADE := 16.0
const STEP := 8.0
var id: String
var kind: Kind
var points := PackedVector2Array()
var levels := PackedFloat32Array()
var along := PackedFloat32Array()
var bounds: Rect2

## Same layer order as the ground material at a junction.
static func contact(road: Dictionary, y: float) -> Contact:
	if not road.has("edges") or absf(y - road.height) >= 1.5: return Contact.NONE
	var edges: Color = road.edges
	if edges.r <= 0: return Contact.ASPHALT
	if edges.g <= 0: return Contact.GRAVEL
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
func grade(world: OpenWorldField, start: float, finish: float) -> bool:
	var limit: float = GRADE[kind]
	var total := along[-1]
	if absf(finish - start) > (total - 20.0) * limit: return false
	var flooded := 0.0
	var raw := PackedFloat32Array()
	var protect := PackedFloat32Array()
	for i in points.size():
		var sample := world.terrain(points[i])
		var h: float = sample.height
		protect.append(maxf(0.0, sample.clearance - 6.0) * limit)
		if h < OpenWorldField.RIVER_LEVEL:
			if i: flooded += along[i] - along[i-1]
			if flooded > 65.0: return false
		else:
			flooded = 0.0
		raw.append(h)
		levels.append(maxf(h, OpenWorldField.RIVER_LEVEL + 0.8))
	for pass_index in 5:
		var previous := levels.duplicate()
		for i in range(1, levels.size() - 1):
			levels[i] = (previous[i-1] + previous[i] * 2.0 + previous[i+1]) * 0.25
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
	return true
