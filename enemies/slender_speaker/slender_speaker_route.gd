extends RefCounted
## Follows a navigation path by its ground plan. Terrain polygons span whole
## slopes, so their surface can lie metres above or below the real floor. Any
## 3D distance to them turned the giant back, or circled it, on open hillsides.
const WAYPOINT_RADIUS := 1.5
const CAREFUL_RADIUS := 0.6
## Leaving the planned line by this much means the route must be planned again.
const MAX_DEVIATION := 4.0
## Search column for the polygon above or below a point standing on the floor.
const SURFACE_REACH := 10.0
## Farther than this from navigation, first walk back onto it.
const OFF_NAVIGATION := 0.75
## Bodies and goals beside an obstacle still count as on the map this near it.
const COVER_GAP := 2.0
## Corners sharper than this are worth slowing down for.
const CORNER_ANGLE := deg_to_rad(20.0)
const CORNER_SPEED := 3.0
## Navigation puts points on every tile seam it crosses. Those this near a
## straight line are not corners: turning for one swings the body off the line.
const STRAIGHT := 0.3

var path := PackedVector3Array()
## How closely corners are rounded. Smaller after the body caught on something.
var radius := WAYPOINT_RADIUS
var index := 0
var goal := Vector3.INF

func clear() -> void:
	path = PackedVector3Array()
	index = 0
	goal = Vector3.INF

## The navigation surface straight above or below the point; beside any
## navigation, the nearest place on it.
static func surface(map: RID, point: Vector3) -> Vector3:
	var above := point + Vector3.UP * SURFACE_REACH
	var below := point - Vector3.UP * SURFACE_REACH
	# The crossing test alone costs a fraction of the nearest-place search.
	var crossing := NavigationServer3D.map_get_closest_point_to_segment(map, above, below, true)
	if _gap(crossing, point) < 0.01: return crossing
	return NavigationServer3D.map_get_closest_point_to_segment(map, above, below)

## Whether the map reaches the ground at the point, not just somewhere near it.
static func covers(map: RID, point: Vector3) -> bool:
	return _gap(surface(map, point), point) <= COVER_GAP

func plan(map: RID, from: Vector3, to: Vector3) -> void:
	goal = to
	var start := surface(map, from)
	path = straighten(NavigationServer3D.map_get_path(map, start, surface(map, to), true))
	index = 0
	if path.size() > 1 and _gap(start, from) <= OFF_NAVIGATION: index = 1

## Leaves out every point the straight line between its neighbours nearly touches.
static func straighten(points: PackedVector3Array) -> PackedVector3Array:
	if points.size() < 3: return points
	var kept := PackedVector3Array([points[0]])
	var last := 0
	for end in range(2, points.size()):
		for between in range(last + 1, end):
			var nearest := Geometry2D.get_closest_point_to_segment(_flat(points[between]), _flat(points[last]), _flat(points[end]))
			if nearest.distance_to(_flat(points[between])) <= STRAIGHT: continue
			last = end - 1
			kept.append(points[last])
			break
	kept.append(points[-1])
	return kept

## Moves past reached corners and returns the point to walk toward.
func advance(position: Vector3) -> Vector3:
	if path.is_empty(): return position
	while index < path.size() - 1:
		var corner := path[index]
		if _gap(position, corner) >= radius and not _passed(position): break
		index += 1
	return path[index]

func strayed(position: Vector3) -> bool:
	if path.is_empty() or index == 0: return false
	var nearest := Geometry2D.get_closest_point_to_segment(_flat(position), _flat(path[index - 1]), _flat(path[index]))
	return nearest.distance_to(_flat(position)) > MAX_DEVIATION

func remaining(position: Vector3) -> float:
	if path.is_empty(): return 0.0
	var result := _gap(position, path[index])
	for step in range(index, path.size() - 1): result += _gap(path[step], path[step + 1])
	return result

## The speed from which the body can still brake for every corner ahead.
func corner_speed(position: Vector3, speed: float, braking: float) -> float:
	if path.is_empty(): return speed
	var reach := speed * speed / (2.0 * maxf(braking, 0.1))
	var distance := _gap(position, path[index])
	var incoming := _flat(path[index]) - _flat(position)
	for step in range(index, path.size() - 1):
		if distance > reach: break
		var outgoing := _flat(path[step + 1]) - _flat(path[step])
		if incoming.length_squared() > 0.01 and outgoing.length_squared() > 0.01:
			var angle := absf(incoming.angle_to(outgoing))
			if angle > CORNER_ANGLE:
				var through := maxf(CORNER_SPEED, speed * (1.0 - angle / (PI * 0.5)))
				speed = minf(speed, sqrt(through * through + 2.0 * braking * maxf(0.0, distance - radius)))
		distance += outgoing.length()
		incoming = outgoing
	return speed

## A body carried past a corner continues along the next leg, not back to it.
func _passed(position: Vector3) -> bool:
	var corner := _flat(path[index])
	var leg := _flat(path[index + 1]) - corner
	var offset := _flat(position) - corner
	if leg.length_squared() < 0.0001: return true
	return offset.dot(leg) > 0.0 and absf(offset.cross(leg.normalized())) < radius

static func _flat(point: Vector3) -> Vector2:
	return Vector2(point.x, point.z)

static func _gap(a: Vector3, b: Vector3) -> float:
	return _flat(a).distance_to(_flat(b))
