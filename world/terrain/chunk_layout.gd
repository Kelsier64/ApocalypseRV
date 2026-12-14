extends RefCounted
class_name ChunkLayout
## Keys increase east (+X) and forward (-Z). Rectangles are in world XZ.
## The highway is a single column. Its row stays the original RNG band.
var square := false
var radius := 2

static func highway(bands: Array) -> Array[Vector2i]:
	var keys: Array[Vector2i] = []
	for band: int in bands: keys.append(Vector2i(0, band))
	return keys

static func valid_highway_key(key: Variant) -> bool:
	return key is Vector2i and key.x == 0 and absi(key.y) <= 1000000

func at(point: Vector3, profile: WorldProfile) -> Vector2i:
	var side := profile.chunk_length
	return Vector2i(floori(point.x / side) if square else 0, floori(-point.z / side))

func rect(key: Vector2i, profile: WorldProfile) -> Rect2:
	var side := profile.chunk_length
	var half := profile.terrain_half_width
	return Rect2(key.x * side if square else -half, -(key.y + 1) * side, side if square else 2.0 * half, side)

func span(first: Vector2i, last: Vector2i, padding := 0) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var left := first.x - padding if square else 0
	var right := last.x + padding if square else 0
	for row in range(first.y - padding, last.y + padding + 1):
		for column in range(left, right + 1):
			result.append(Vector2i(column, row))
	return result

func covering(box: AABB, profile: WorldProfile, padding := 0) -> Array[Vector2i]:
	var a := at(box.position, profile)
	var b := at(box.end, profile)
	return span(a.min(b), a.max(b), padding)

func window(center: Vector2i, profile: WorldProfile) -> Array[Vector2i]:
	if square: return span(center, center, radius)
	return span(center - Vector2i(0, profile.chunks_behind), center + Vector2i(0, profile.chunks_ahead))

func neighbours(key: Vector2i) -> Array[Vector2i]:
	var keys := span(key, key, 1)
	keys.erase(key)
	return keys

## Four-connected corridor, including both shoulders of a diagonal crossing.
func corridor(from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var count := maxi(absi(to.x - from.x), absi(to.y - from.y))
	var previous := from
	for i in range(1, count + 1):
		var cell := Vector2i(Vector2(from).lerp(Vector2(to), float(i) / count).round())
		if previous.x != cell.x and previous.y != cell.y:
			result.append(Vector2i(previous.x, cell.y))
			result.append(Vector2i(cell.x, previous.y))
		result.append(cell)
		previous = cell
	return result

static func distance_to(box: Rect2, point: Vector2) -> float:
	return point.distance_to(point.clamp(box.position, box.end))

func clearance(eye: Vector3, complete: Dictionary, profile: WorldProfile) -> float:
	var current := at(eye, profile)
	if not complete.has(current): return 0.0
	if not square:
		var first := current
		var last := current
		while complete.has(first - Vector2i.DOWN): first -= Vector2i.DOWN
		while complete.has(last + Vector2i.DOWN): last += Vector2i.DOWN
		# Non-playable distant side meshes extend beyond both edges.
		return minf(rect(first, profile).end.y - eye.z, eye.z - rect(last, profile).position.y)
	var nearest := INF
	var point := Vector2(eye.x, eye.z)
	# A missing cell can limit sight only at a boundary of the completed union.
	for key: Vector2i in complete:
		for offset in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var next: Vector2i = key + offset
			if not complete.has(next):
				nearest = minf(nearest, distance_to(rect(next, profile), point))
	return nearest

## First contact of a moving visibility circle with the cell. Test sides
## and corners separately so a diagonal approach does not use a square fog mask.
static func arrival(box: Rect2, point: Vector2, velocity: Vector2, reach: float) -> float:
	if distance_to(box, point) <= reach: return 0.0
	var speed_squared := velocity.length_squared()
	if speed_squared < 0.0001: return INF
	var first := INF
	for axis in 2:
		if is_zero_approx(velocity[axis]): continue
		var edge := box.position[axis] - reach if velocity[axis] > 0 else box.end[axis] + reach
		var t := (edge - point[axis]) / velocity[axis]
		var along := point[1-axis] + velocity[1-axis] * t
		if t >= 0 and along >= box.position[1-axis] and along <= box.end[1-axis]: first = minf(first, t)
	for corner: Vector2 in [box.position, box.end, Vector2(box.position.x, box.end.y), Vector2(box.end.x, box.position.y)]:
		var delta := corner - point
		var projection := delta.dot(velocity)
		var discriminant := projection * projection - speed_squared * (delta.length_squared() - reach * reach)
		if projection > 0 and discriminant >= 0:
			first = minf(first, (projection - sqrt(discriminant)) / speed_squared)
	return first
