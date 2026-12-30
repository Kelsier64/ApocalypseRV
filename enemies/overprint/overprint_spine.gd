extends RefCounted
class_name OverprintSpine
## The line the mass lies along. The front follows the heading, the rest follows the
## trail the actor has left, and every station measures the room left around it. The
## visual bends and presses the model onto this line, so a narrow collider can carry a
## body wider than the corridor, and contact tests use the same shape the player sees.

## The most stations the shader takes.
const MAX_COUNT := 32
const SPACING := 0.5
const MAX_LENGTH := MAX_COUNT * SPACING
## Model depth of station 0. The model faces -Z.
const FRONT := -3.0
## The station that sits on the actor.
const LEAD := 3
## First station with solid body around it, and first deep enough to hide a whole body.
const BODY_START := 1
const CORE_START := 4
const HALF_WIDTH := 1.9
## Half width that counts as touching. The outermost hands are thin.
const TOUCH_WIDTH := 1.4
const HANDS_WIDTH := 0.6
const PROBE_HEIGHT := 1.2
const ROOF := 3.4
## Turning on the spot uses up as much body as walking an arc of this radius, so the
## body gathers in the bend and no part of it swings round at once.
const BEND_RADIUS := 0.75
## Length of trail between two samples. Shorter wiggles leave none.
const TRAIL_STEP := 0.15
## A longer step than this is a placement, not a walk.
const PLACED := 2.0
const COIL_STEP := 0.25
## How far a station may lie beside the trail to find room, and how fast that may grow along the body.
const MAX_SHIFT := 1.0
const SHIFT_PER_STATION := 0.4
const FRONT_RATE := Vector2(3.0, 8.0)
const PRESS_RATE := 7.0
const RELEASE_RATE := 2.5
const CENTRE_RATE := 3.0
const CLIMB_RATE := 6.0

## A sleeping body coils up this far from the middle of a doorway, where the room allows.
const DOOR_ROOM := 3.6

## Middles of the doorways it keeps out of when it is laid out.
var doorways := PackedVector3Array()
## Stations in use, and the last ones with solid body and with room for a whole body inside.
var count := 0
var body_end := 0
var core_end := 0
## Ground points in world space, front first.
var points := PackedVector3Array()
var rights := PackedVector3Array()
## Room to the left and right of each station.
var room := PackedVector2Array()
var roofs := PackedFloat32Array()
var _points_before := PackedVector3Array()
var _rights_before := PackedVector3Array()
var _room_before := PackedVector2Array()
var _roofs_before := PackedFloat32Array()
var _space: PhysicsDirectSpaceState3D
var _mask := 1
var _exclude: Array[RID] = []
var _side_query := PhysicsRayQueryParameters3D.new()
## Where the actor has been, oldest first: ground point, unwrapped yaw and distance walked.
var _trail := PackedVector3Array()
var _yaws := PackedFloat32Array()
var _walked := PackedFloat32Array()
var _yaw := 0.0
var _here := Vector3.ZERO
var _here_walked := 0.0
var _shifts := PackedFloat32Array()
var _front := 1.0

## Sets how far the solid body and whatever trails behind it reach past the model
## origin. A longer body than before carries on from its last station.
func set_length(solid: float, trailing: float) -> void:
	var before := count
	count = mini(ceili((trailing - FRONT) / SPACING) + 1, MAX_COUNT)
	body_end = mini(roundi((solid - FRONT) / SPACING), count - 1)
	core_end = maxi(CORE_START + 1, body_end - 2)
	points.resize(count)
	rights.resize(count)
	room.resize(count)
	roofs.resize(count)
	_shifts.resize(count)
	for i in range(maxi(before, 1), count):
		var place := _behind((i - LEAD) * SPACING)
		points[i] = Vector3(place.x, place.y, place.z)
		rights[i] = _right(place.w)
		_shifts[i] = 0.0
		room[i] = room[i - 1]
		roofs[i] = roofs[i - 1]
	_remember()

## The body ignores everything excluded, except that it rises over whatever soft thing is low enough.
func set_probe(mask: int, exclude: Array[RID], soft: Array[RID] = []) -> void:
	_mask = mask
	_exclude = exclude
	_side_query.collision_mask = mask
	_side_query.exclude = exclude + soft

## Lays the body out behind the actor, coiled away from the walls, and lets it settle.
func reset(space: PhysicsDirectSpaceState3D, origin: Vector3, heading: Vector3) -> void:
	_space = space
	_yaw = _yaw_of(heading)
	_lay_trail(origin)
	_front = 1.0
	for i in count:
		points[i] = origin
		rights[i] = _right(_yaw)
		room[i] = Vector2.ONE * HALF_WIDTH
		roofs[i] = ROOF
		_shifts[i] = 0.0
	for _step in 40: advance(space, origin, heading, 0.05)
	_remember()

## Lays the line out without letting the body settle, which is quick enough to try many places.
func lay(space: PhysicsDirectSpaceState3D, origin: Vector3, heading: Vector3) -> void:
	_space = space
	_yaw = _yaw_of(heading)
	_lay_trail(origin)
	for i in count:
		var place := _behind((i - LEAD) * SPACING)
		points[i] = Vector3(place.x, place.y, place.z)
		rights[i] = _right(place.w)
		var from := points[i] + Vector3.UP * PROBE_HEIGHT
		if i < LEAD: points[i] += heading * minf((LEAD - i) * SPACING, maxf(_clear(from, heading, LEAD * SPACING + 0.3) - 0.3, 0.0))
		from = points[i] + Vector3.UP * PROBE_HEIGHT
		room[i] = Vector2(_clear(from, -rights[i], HALF_WIDTH), _clear(from, rights[i], HALF_WIDTH))

## The middle and both sides of every station with body around it. The tail is thin.
func outline() -> PackedVector3Array:
	var result := PackedVector3Array()
	for i in range(BODY_START, count):
		var sides := room[i].min(Vector2.ONE * (HALF_WIDTH if i <= body_end else HANDS_WIDTH))
		result.append_array([points[i], points[i] - rights[i] * sides.x, points[i] + rights[i] * sides.y])
	return result

func advance(space: PhysicsDirectSpaceState3D, origin: Vector3, heading: Vector3, delta: float) -> void:
	_space = space
	if origin.distance_to(_here) > PLACED:
		reset(space, origin, heading)
		return
	_remember()
	_yaw += wrapf(_yaw_of(heading) - _yaw, -PI, PI)
	_walk(origin)
	var length := LEAD * SPACING
	var ahead := clampf((_clear(origin + Vector3.UP * PROBE_HEIGHT, heading, length + 0.3) - 0.3) / length, 0.05, 1.0)
	_front = move_toward(_front, ahead, (FRONT_RATE.y if ahead < _front else FRONT_RATE.x) * delta)
	var measured := PackedVector2Array()
	var cursor := _trail.size() - 1
	for i in count:
		var place := Vector4(origin.x, origin.y, origin.z, _yaw)
		if i < LEAD:
			var point := origin + heading * (LEAD - i) * SPACING * _front
			place = Vector4(point.x, point.y, point.z, _yaw)
		elif i > LEAD:
			var at := _here_walked - (i - LEAD) * SPACING
			while cursor > 0 and _walked[cursor] > at: cursor -= 1
			place = _between(cursor, at)
		rights[i] = _right(place.w)
		var point := Vector3(place.x, points[i].y, place.z)
		var from := Vector3(place.x, place.y + PROBE_HEIGHT, place.z)
		var wide := HALF_WIDTH + MAX_SHIFT
		var sides := Vector2(_clear(from, -rights[i], wide), _clear(from, rights[i], wide))
		if i > LEAD:
			# Beside a wall it moves over just enough to lie at its full width.
			var wanted := (sides.y - sides.x) * 0.5
			if sides.x + sides.y >= HALF_WIDTH * 2.0: wanted = clampf(0.0, HALF_WIDTH - sides.x, sides.y - HALF_WIDTH)
			var most := minf(MAX_SHIFT, SHIFT_PER_STATION * (i - LEAD))
			_shifts[i] = move_toward(_shifts[i], clampf(wanted, -most, most), CENTRE_RATE * delta)
			var shift := clampf(_shifts[i], minf(0.0, 0.3 - sides.x), maxf(0.0, sides.y - 0.3))
			point += rights[i] * shift
			sides += Vector2(shift, -shift)
		measured.append(sides.min(Vector2.ONE * HALF_WIDTH))
		points[i] = point
		_settle_height(i, origin.y if i < LEAD else place.y, delta)
	for i in count:
		# A door leaf is thinner than the gap between two stations.
		var tightest := measured[i]
		for next in [maxi(i - 1, 0), mini(i + 1, count - 1)]: tightest = tightest.min(measured[next])
		room[i] = Vector2(_press(room[i].x, tightest.x, delta), _press(room[i].y, tightest.y, delta))

static func _yaw_of(heading: Vector3) -> float:
	return atan2(-heading.x, -heading.z)

static func _right(yaw: float) -> Vector3:
	return Vector3(cos(yaw), 0.0, -sin(yaw))

static func _back(yaw: float) -> Vector3:
	return Vector3(sin(yaw), 0.0, cos(yaw))

func _walk(origin: Vector3) -> void:
	var last := _trail.size() - 1
	var step := maxf((origin - _trail[last]).slide(Vector3.UP).length(), absf(_yaw - _yaws[last]) * BEND_RADIUS)
	_here = origin
	_here_walked = _walked[last] + step
	if step < TRAIL_STEP: return
	_trail.append(origin)
	_yaws.append(_yaw)
	_walked.append(_here_walked)
	if _here_walked - _walked[0] < MAX_LENGTH * 2.0: return
	var first := 0
	while _here_walked - _walked[first + 1] > MAX_LENGTH: first += 1
	_trail = _trail.slice(first)
	_yaws = _yaws.slice(first)
	_walked = _walked.slice(first)

## The trail between one sample and the next, or the actor itself: ground point and yaw.
func _between(index: int, at: float) -> Vector4:
	var from := Vector4(_trail[index].x, _trail[index].y, _trail[index].z, _yaws[index])
	var last := index + 1 >= _trail.size()
	var to := Vector4(_here.x, _here.y, _here.z, _yaw) if last else Vector4(_trail[index + 1].x, _trail[index + 1].y, _trail[index + 1].z, _yaws[index + 1])
	var length := (_here_walked if last else _walked[index + 1]) - _walked[index]
	return from if length <= 0.0 else from.lerp(to, clampf((at - _walked[index]) / length, 0.0, 1.0))

func _behind(distance: float) -> Vector4:
	var at := _here_walked - maxf(distance, 0.0)
	var cursor := _trail.size() - 1
	while cursor > 0 and _walked[cursor] > at: cursor -= 1
	return _between(cursor, at) if cursor >= 0 else Vector4.ZERO

## A trail for a body that has not walked yet. It winds back from the actor and turns away from walls.
func _lay_trail(origin: Vector3) -> void:
	_trail = PackedVector3Array([origin])
	_yaws = PackedFloat32Array([_yaw])
	_walked = PackedFloat32Array([0.0])
	var at := origin
	var yaw := _yaw
	var turn := COIL_STEP / BEND_RADIUS
	var side := 1.0
	for step in ceili(MAX_LENGTH / COIL_STEP):
		var eye := at + Vector3.UP * PROBE_HEIGHT
		var chosen := 0.0
		var space_there := _lying_room(eye, yaw)
		for option: float in [side * 0.5, side, -side * 0.5, -side]:
			var room_there := _lying_room(eye, yaw + option * turn)
			if room_there > space_there + 0.02:
				space_there = room_there
				chosen = option
		if chosen != 0.0: side = signf(chosen)
		yaw += chosen * turn
		if space_there > COIL_STEP + 0.4: at += _back(yaw) * COIL_STEP
		_trail.append(at)
		_yaws.append(yaw)
		_walked.append(-(step + 1) * COIL_STEP)
	_trail.reverse()
	_yaws.reverse()
	_walked.reverse()
	_here = origin
	_here_walked = 0.0

## How far a body being laid out can wind back this way before a wall or a doorway.
func _lying_room(eye: Vector3, yaw: float) -> float:
	var way := _back(yaw)
	var free := minf(_clear(eye, way, 1.6), 1.5)
	for door in doorways:
		if absf(door.y + PROBE_HEIGHT - eye.y) > 2.0: continue
		var to_door := (door - eye).slide(Vector3.UP)
		var along := to_door.dot(way)
		if along <= 0.0: continue
		var beside := to_door.length_squared() - along * along
		if beside < DOOR_ROOM * DOOR_ROOM: free = minf(free, maxf(along - sqrt(DOOR_ROOM * DOOR_ROOM - beside), 0.0))
	return free

func _settle_height(i: int, near: float, delta: float) -> void:
	var from := Vector3(points[i].x, near + PROBE_HEIGHT, points[i].z)
	var down := _ray(from, from + Vector3.DOWN * (PROBE_HEIGHT + 0.9))
	var ground: float = down.position.y if not down.is_empty() else near
	points[i].y = move_toward(points[i].y, ground, CLIMB_RATE * delta)
	var over := _clear(from, Vector3.UP, ROOF)
	roofs[i] = move_toward(roofs[i], minf(ROOF, from.y + over - points[i].y), PRESS_RATE * delta)

func _press(current: float, wanted: float, delta: float) -> float:
	return move_toward(current, maxf(wanted, 0.3), (PRESS_RATE if wanted < current else RELEASE_RATE) * delta)

func _clear(from: Vector3, direction: Vector3, length: float) -> float:
	_side_query.from = from
	_side_query.to = from + direction * length
	var hit := _space.intersect_ray(_side_query)
	return length if hit.is_empty() or hit.collider is RigidBody3D else from.distance_to(hit.position)

func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, to, _mask, _exclude)
	var hit := _space.intersect_ray(query)
	# Loose things are shoved aside, so they never shape the body.
	return {} if not hit.is_empty() and hit.collider is RigidBody3D else hit

## Centre of the part of the body, or of the hands reaching ahead of it, that covers
## a standing point. INF when nothing does.
func covering(feet: Vector3, radius: float, reach: float) -> Vector3:
	for i in range(BODY_START, body_end):
		var closest := _closest(feet, points[i], points[i + 1])
		var offset := feet - closest
		if offset.y < -1.4 or offset.y > 2.2: continue
		var side := offset.slide(Vector3.UP)
		var space_there := room[i].min(room[i + 1])
		var limit := space_there.y if side.dot(rights[i]) > 0.0 else space_there.x
		if side.length() < minf(limit, TOUCH_WIDTH) + radius: return closest
	if reach > 0.0:
		var front := points[BODY_START]
		var tip := front + (points[0] - points[LEAD]).slide(Vector3.UP).normalized() * reach
		var hand := _closest(feet, front, tip)
		if absf(feet.y - hand.y) < 1.6 and (feet - hand).slide(Vector3.UP).length() < HANDS_WIDTH + radius: return hand
	return Vector3.INF

## The point of the body's line closest to at. inside keeps to the thick middle.
func nearest(at: Vector3, inside := false) -> Vector3:
	var span := Vector2i(CORE_START, core_end) if inside else Vector2i(BODY_START, body_end)
	var best := points[span.x]
	for i in range(span.x, span.y):
		var closest := _closest(at, points[i], points[i + 1])
		if (at - closest).slide(Vector3.UP).length() < (at - best).slide(Vector3.UP).length(): best = closest
	return best

func _closest(to: Vector3, a: Vector3, b: Vector3) -> Vector3:
	var flat := (b - a).slide(Vector3.UP)
	var share := 0.0 if flat.length_squared() < 0.0001 else clampf((to - a).slide(Vector3.UP).dot(flat) / flat.length_squared(), 0.0, 1.0)
	return a.lerp(b, share)

## Lowers the whole body, through the floor if need be.
func drop(distance: float) -> void:
	_remember()
	for i in count: points[i].y -= distance

func _remember() -> void:
	_points_before = points.duplicate()
	_rights_before = rights.duplicate()
	_room_before = room.duplicate()
	_roofs_before = roofs.duplicate()

## Shader rows between the last two physics steps: ground point and headroom, then
## the right-hand direction on the ground with the room to the left and right.
func rows(fraction: float) -> Array[PackedVector4Array]:
	var line := PackedVector4Array()
	var flank := PackedVector4Array()
	for i in count:
		var point := _points_before[i].lerp(points[i], fraction)
		var right := _rights_before[i].lerp(rights[i], fraction)
		var sides := _room_before[i].lerp(room[i], fraction)
		line.append(Vector4(point.x, point.y, point.z, lerpf(_roofs_before[i], roofs[i], fraction)))
		flank.append(Vector4(right.x, right.z, sides.x, sides.y))
	return [line, flank]
