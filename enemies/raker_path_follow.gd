extends RefCounted
## Turns a navigation path into one steady arc. Navigation paths graze the inner
## side of every corner, so walking them point by point means stopping there to
## pivot. This swings each corner a little wide and steers for a point further
## along, which starts the turn early. Every shortcut must stay on the mesh.

## How far a corner may swing away from its inner side.
const CORNER_ROOM := 0.35
## Corners turning less than this need no room.
const CORNER_ANGLE := deg_to_rad(15.0)
const LOOKAHEAD_SECONDS := 0.3
const LOOKAHEAD_RANGE := Vector2(0.5, 2.0)
## Largest horizontal gap to the mesh that still counts as standing on it.
const MESH_TOLERANCE := 0.08
## Largest height above or below it, so no shortcut leads from one stair flight to the next.
const HEIGHT_TOLERANCE := 0.5
const SAMPLE_SPACING := 0.35
## Furthest a body pressed against a wall stands from the mesh.
const WALL_GAP := 0.5
const CORNER_REACHED := 0.1
## A passed corner further away than this no longer hides the next point.
const CORNER_STRIDE := 1.0

var _path := PackedVector3Array()
var _route := PackedVector3Array()


## Direction to steer from origin, or zero when the path should be followed as is.
## origin is at mesh height; index is the next point of path to reach.
func direction(map: RID, path: PackedVector3Array, index: int, origin: Vector3, speed: float) -> Vector3:
	if index >= path.size(): return Vector3.ZERO
	if path != _path:
		_path = path.duplicate()
		_route = _widen(map, path)
	# The mesh keeps further from walls than the body does, so a body brushing a
	# wall stands just off it. Judge the way ahead from the mesh beside it.
	var ground := NavigationServer3D.map_get_closest_point(map, origin)
	if (ground - origin).slide(Vector3.UP).length() > WALL_GAP or absf(ground.y - origin.y) > HEIGHT_TOLERANCE: return Vector3.ZERO
	var lookahead := clampf(speed * LOOKAHEAD_SECONDS, LOOKAHEAD_RANGE.x, LOOKAHEAD_RANGE.y)
	# A corner counts as reached from a stride away. While it still hides the
	# next point, steer around it instead of pushing into the wall.
	# Between two meshes the path crosses a navigation link, which is followed as it is.
	var hidden := index > 0 and (_route[index - 1] - origin).slide(Vector3.UP).length() < CORNER_STRIDE and clear(map, _path[index - 1], _path[index])
	for from: int in ([index, index - 1] if hidden else [index]):
		for share: float in [1.0, 0.6, 0.3]:
			var aim := _along(from, ground, lookahead * share)
			if clear(map, ground, aim) and (aim - origin).slide(Vector3.UP).length() > CORNER_REACHED:
				return (aim - origin).slide(Vector3.UP).normalized()
	if hidden:
		var offset := (_path[index - 1] - origin).slide(Vector3.UP)
		if offset.length() > CORNER_REACHED: return offset.normalized()
	return Vector3.ZERO


func _widen(map: RID, path: PackedVector3Array) -> PackedVector3Array:
	var route := path.duplicate()
	for i in range(1, path.size() - 1):
		var into := (path[i] - path[i - 1]).slide(Vector3.UP).normalized()
		var out := (path[i + 1] - path[i]).slide(Vector3.UP).normalized()
		if into.angle_to(out) < CORNER_ANGLE: continue
		var outward := (into - out).normalized()
		for room: float in [CORNER_ROOM, CORNER_ROOM * 0.5]:
			if clear(map, path[i], path[i] + outward * room):
				route[i] = path[i] + outward * room
				break
	return route


func _along(index: int, origin: Vector3, distance: float) -> Vector3:
	var from := origin
	for i in range(index, _route.size()):
		var length := from.distance_to(_route[i])
		if length >= distance: return from.move_toward(_route[i], distance)
		distance -= length
		from = _route[i]
	return from


## Whether a straight line stays on the mesh.
func clear(map: RID, from: Vector3, to: Vector3) -> bool:
	var steps := maxi(1, ceili(from.distance_to(to) / SAMPLE_SPACING))
	for step in range(1, steps + 1):
		var sample := from.lerp(to, float(step) / steps)
		var gap := NavigationServer3D.map_get_closest_point(map, sample) - sample
		if gap.slide(Vector3.UP).length() > MESH_TOLERANCE or absf(gap.y) > HEIGHT_TOLERANCE: return false
	return true
