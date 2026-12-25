extends RefCounted
class_name OverprintSpine
## The line the mass lies along. The front follows the heading, the rest is towed
## behind it, and every station measures the room left around it. The visual bends
## and presses the model onto this line, so a narrow collider can carry a body
## wider than the corridor, and contact tests use the same shape the player sees.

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
const MAX_BEND := deg_to_rad(38.0)
## Where a wall is in the way of the body behind, it coils aside by shares of MAX_BEND.
const COIL: Array[float] = [0.5, 1.0]
const PRESS_RATE := 7.0
const RELEASE_RATE := 2.5
const CENTRE_RATE := 3.0
const CLIMB_RATE := 6.0

## Stations in use, and the last ones with solid body and with room for a whole body inside.
var count := 0
var body_end := 0
var core_end := 0
var _coil_side := 1.0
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
	for i in range(maxi(before, 1), count):
		points[i] = points[i - 1] + (points[i - 1] - points[i - 2]).limit_length(SPACING) if i > 1 else points[0]
		rights[i] = rights[i - 1]
		room[i] = room[i - 1]
		roofs[i] = roofs[i - 1]
	_remember()

func set_probe(mask: int, exclude: Array[RID]) -> void:
	_mask = mask
	_exclude = exclude

## Lays the body out straight, then lets it settle into the space around it.
func reset(space: PhysicsDirectSpaceState3D, origin: Vector3, heading: Vector3) -> void:
	for i in count:
		points[i] = origin + heading * (LEAD - i) * SPACING
		rights[i] = heading.cross(Vector3.UP)
		room[i] = Vector2.ONE * HALF_WIDTH
		roofs[i] = ROOF
	for _step in 40: advance(space, origin, heading, 0.05)
	_remember()

func advance(space: PhysicsDirectSpaceState3D, origin: Vector3, heading: Vector3, delta: float) -> void:
	_space = space
	_remember()
	_lead(origin, heading)
	_tow(heading)
	var measured := PackedVector2Array()
	for i in count:
		var forward := (points[maxi(i - 1, 0)] - points[mini(i + 1, count - 1)]).slide(Vector3.UP)
		forward = heading if forward.length_squared() < 0.0001 else forward.normalized()
		rights[i] = forward.cross(Vector3.UP)
		var from := points[i] + Vector3.UP * PROBE_HEIGHT
		var sides := Vector2(_clear(from, -rights[i], HALF_WIDTH), _clear(from, rights[i], HALF_WIDTH))
		measured.append(sides)
		if i > LEAD:
			# A towed line cuts corners. Pull it back towards the middle of the gap.
			var shift := clampf(sides.y - sides.x, -1.0, 1.0) * 0.5
			points[i] += rights[i] * clampf(shift, -CENTRE_RATE * delta, CENTRE_RATE * delta)
		_settle_height(i, origin, delta)
	for i in count:
		# A door leaf is thinner than the gap between two stations.
		var tightest := measured[i]
		for next in [maxi(i - 1, 0), mini(i + 1, count - 1)]: tightest = tightest.min(measured[next])
		room[i] = Vector2(_press(room[i].x, tightest.x, delta), _press(room[i].y, tightest.y, delta))

func _lead(origin: Vector3, heading: Vector3) -> void:
	var length := LEAD * SPACING
	var share := clampf((_clear(origin + Vector3.UP * PROBE_HEIGHT, heading, length + 0.3) - 0.3) / length, 0.05, 1.0)
	for i in LEAD + 1:
		var point := origin + heading * (LEAD - i) * SPACING * share
		points[i] = Vector3(point.x, points[i].y, point.z)

func _tow(heading: Vector3) -> void:
	var along := -heading
	for i in range(LEAD + 1, count):
		var ahead := points[i - 1]
		var away := (points[i] - ahead).slide(Vector3.UP)
		away = along if away.length_squared() < 0.0001 else away.normalized()
		var bend := along.signed_angle_to(away, Vector3.UP)
		var eye := ahead + Vector3.UP * PROBE_HEIGHT
		var straight := along
		along = straight.rotated(Vector3.UP, clampf(bend, -MAX_BEND, MAX_BEND))
		var space_there := _clear(eye, along, SPACING + 0.2)
		if space_there < SPACING:
			for side: float in [_coil_side, -_coil_side]:
				for share in COIL:
					var turned := straight.rotated(Vector3.UP, side * share * MAX_BEND)
					var room_there := _clear(eye, turned, SPACING + 0.2)
					if room_there <= space_there + 0.05: continue
					space_there = room_there
					along = turned
					_coil_side = side
				if space_there >= SPACING: break
		var distance := minf(SPACING, maxf(0.08, space_there - 0.2))
		points[i] = Vector3(ahead.x + along.x * distance, points[i].y, ahead.z + along.z * distance)

func _settle_height(i: int, origin: Vector3, delta: float) -> void:
	var near := origin.y if i <= LEAD else points[i - 1].y
	var from := Vector3(points[i].x, near + PROBE_HEIGHT, points[i].z)
	var down := _ray(from, from + Vector3.DOWN * (PROBE_HEIGHT + 0.9))
	var ground: float = down.position.y if not down.is_empty() else near
	points[i].y = move_toward(points[i].y, ground, CLIMB_RATE * delta)
	var over := _clear(from, Vector3.UP, ROOF)
	roofs[i] = move_toward(roofs[i], minf(ROOF, from.y + over - points[i].y), PRESS_RATE * delta)

func _press(current: float, wanted: float, delta: float) -> float:
	return move_toward(current, maxf(wanted, 0.3), (PRESS_RATE if wanted < current else RELEASE_RATE) * delta)

func _clear(from: Vector3, direction: Vector3, length: float) -> float:
	var hit := _ray(from, from + direction * length)
	return length if hit.is_empty() else from.distance_to(hit.position)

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
