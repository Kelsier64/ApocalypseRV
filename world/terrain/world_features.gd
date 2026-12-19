extends RefCounted
class_name WorldFeatures
## Shared plan shapes for ponds, tracks and field pads: the open-world region
## planner builds the plans, and these helpers apply them to the terrain.
## Distance at which the terrain's track channel saturates (vertex colour alpha).
const TRACK_REACH := 8.0
const NONE := {}
# Indexed by TerrainLandforms.KINDS: meadow, cliff, wetland, ridge, canyon, basin.
const POND_CHANCE := [0.40, 0.05, 0.85, 0.04, 0.05, 0.45]
const FIELD_CHANCE := [0.75, 0.30, 0.45, 0.35, 0.30, 0.45]
const FIELD := [["hay_field", "tractor", "fence_run", "fence_run"], ["ruin", "container_dump"], ["fence_run", "tractor", "ruin"],
	["ruin", "container_dump"], ["ruin", "container_dump"], ["ruin", "fence_run", "log_landing"]]
const FIELD_RADIUS := {"hay_field": 15.0, "tractor": 4.5, "ruin": 8.0, "container_dump": 8.0, "log_landing": 9.0, "fence_run": 0.0}

static func apply_plan(plan: Dictionary, x: float, z: float, height: float) -> Dictionary:
	var rect: Rect2 = plan.rect
	if not rect.has_point(Vector2(x, z)): return NONE
	var reserved := false
	var gravel := 0.0
	var water := -INF
	var bank := 0.0
	var track_distance := 1.0
	var touched := false
	var point := Vector2(x, z)
	for track: Dictionary in plan.tracks:
		var bounds: Rect2 = track.rect
		if not bounds.has_point(point): continue
		var centre: Vector3 = track.centre
		var radius: float = track.radius
		var hit := _track_sample(track, point)
		if hit.x < 9.0:
			touched = true
			height = lerpf(height, hit.y, 1.0 - smoothstep(2.4, 9.0, hit.x))
			track_distance = minf(track_distance, hit.x / TRACK_REACH)
			reserved = reserved or hit.x < 3.4
		var distance := point.distance_to(Vector2(centre.x, centre.z))
		if distance < radius + 8.0:
			touched = true
			height = lerpf(height, centre.y, 1.0 - smoothstep(radius, radius + 8.0, distance))
			gravel = maxf(gravel, 0.55 * (1.0 - smoothstep(radius - 5.0, radius, distance)))
			reserved = reserved or distance < radius
	for pond: Dictionary in plan.ponds:
		var distance := point.distance_to(Vector2(pond.x, pond.z))
		if distance >= float(pond.r) * 1.35 + 14.0: continue
		var shore := pond_radius(pond, atan2(z - float(pond.z), x - float(pond.x)))
		if distance >= shore + 14.0: continue
		touched = true
		var level: float = pond.level
		if distance <= shore:
			height = level - float(pond.depth) * (1.0 - smoothstep(0.35, 1.0, distance / shore))
			water = level
		else:
			var rim := level + 0.5 * smoothstep(shore, shore + 6.0, distance)
			height = lerpf(height, rim, 1.0 - smoothstep(shore + 4.0, shore + 14.0, distance))
		reserved = reserved or distance < shore + 1.5
		bank = maxf(bank, smoothstep(shore - 3.0, shore + 0.5, distance) * (1.0 - smoothstep(shore + 3.0, shore + 10.0, distance)))
	for pad: Dictionary in plan.pads:
		if point.distance_squared_to(Vector2(pad.x, pad.z)) < float(pad.r) * float(pad.r):
			touched = true
			reserved = true
	if not touched: return NONE
	return {"height": height, "reserved": reserved, "gravel": gravel, "water_height": water, "bank": bank, "track": track_distance}

## Irregular analytic shoreline shared by terrain, water mesh and navigation.
static func pond_radius(pond: Dictionary, angle: float) -> float:
	return float(pond.r) * (1.0 + 0.17 * sin(angle * 2.0 + float(pond.phase)) + 0.10 * sin(angle * 3.0 - float(pond.phase) * 1.7) + 0.06 * sin(angle * 5.0 + float(pond.phase) * 0.6))

static func pond_outline(pond: Dictionary, margin: float, count := 28) -> PackedVector3Array:
	var outline := PackedVector3Array()
	for i in range(count):
		var angle := i * TAU / count
		var radius := pond_radius(pond, angle) + margin
		outline.append(Vector3(float(pond.x) + cos(angle) * radius, float(pond.level), float(pond.z) + sin(angle) * radius))
	return outline

static func _track_sample(track: Dictionary, point: Vector2) -> Vector2:
	var points: PackedVector3Array = track.points
	var best := INF
	var height := 0.0
	for i in range(points.size() - 1):
		var a := Vector2(points[i].x, points[i].z)
		var b := Vector2(points[i + 1].x, points[i + 1].z)
		# Segments are 4 m long: skip those that cannot be within the 9 m influence.
		if absf(point.x - a.x) > 13.0 or absf(point.y - a.y) > 13.0: continue
		var ab := b - a
		var t := clampf((point - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
		var distance := point.distance_squared_to(a + ab * t)
		if distance < best:
			best = distance
			height = lerpf(points[i].y, points[i + 1].y, t)
	return Vector2(sqrt(best), height)
