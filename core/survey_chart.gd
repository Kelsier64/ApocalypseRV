extends RefCounted
## Session chart shared by the roof receiver's displays. Coordinates are world XZ.
const TRAIL_LIMIT := 2048
const UNDO_LIMIT := 32
enum Surface { GAP, DIRT, ROAD }

var bearings: Array[Dictionary] = [] ## Previous driver's archived search areas.
var marks := PackedVector2Array()
var lines := PackedVector2Array() # Independent endpoint pairs, including connected runs.
var trail := PackedVector2Array()
var surface := PackedByteArray() # Each entry describes the edge ending at this sample.
var _discarded := 0
var _history: Array[Dictionary] = []

func record_position(origin: Vector2, road: bool) -> void:
	var distance := INF if trail.is_empty() else origin.distance_to(trail[-1])
	if distance < 6.0: return
	trail.append(origin)
	surface.append(Surface.GAP if distance > 50.0 else (Surface.ROAD if road else Surface.DIRT))
	if trail.size() > TRAIL_LIMIT:
		trail.remove_at(0)
		surface.remove_at(0)
		_discarded += 1

func publish(frame: Dictionary) -> void:
	frame.marks = marks.duplicate()
	frame.lines = lines.duplicate()
	frame.trail = trail.duplicate()
	frame.surface = surface.duplicate()

static func nearest(points: PackedVector2Array, point: Vector2, margin: float) -> int:
	var best := -1
	for i in points.size():
		var distance := points[i].distance_to(point)
		if distance < margin:
			best = i
			margin = distance
	return best

static func nearest_line(pairs: PackedVector2Array, point: Vector2, margin: float) -> int:
	var best := -1
	for i in range(0, pairs.size(), 2):
		var distance := point.distance_to(Geometry2D.get_closest_point_to_segment(point, pairs[i], pairs[i + 1]))
		if distance < margin:
			best = i
			margin = distance
	return best

# Total length of the connected segments that share an end with point.
# Ends are exact copies because drawing snaps to them.
static func route_length(pairs: PackedVector2Array, point: Vector2) -> float:
	var seen := {}
	var open: Array[Vector2] = [point]
	var total := 0.0
	while not open.is_empty():
		var end: Vector2 = open.pop_back()
		for i in range(0, pairs.size(), 2):
			if seen.has(i) or (pairs[i] != end and pairs[i + 1] != end): continue
			seen[i] = true
			total += pairs[i].distance_to(pairs[i + 1])
			open.append(pairs[i + 1] if pairs[i] == end else pairs[i])
	return total

static func distance_text(metres: float) -> String:
	return "%d m" % roundi(metres) if metres < 1000.0 else "%.2f km" % (metres / 1000.0)

func _remember(change: Dictionary) -> void:
	_history.append(change)
	if _history.size() > UNDO_LIMIT: _history.pop_front()

func mark(point: Vector2) -> void:
	_remember({"marks": marks.duplicate()})
	marks.append(point)

func connect_points(a: Vector2, b: Vector2) -> bool:
	if a == b: return false
	_remember({"lines": lines.duplicate()})
	lines.append(a)
	lines.append(b)
	return true

func erase_note(point: Vector2, margin: float) -> bool:
	var i := nearest(marks, point, margin)
	if i >= 0:
		_remember({"marks": marks.duplicate()})
		marks.remove_at(i)
		return true
	i = nearest_line(lines, point, margin)
	if i < 0: return false
	_remember({"lines": lines.duplicate()})
	lines.remove_at(i + 1)
	lines.remove_at(i)
	return true

# Sweep the entire stroke between input events, even across a fast mouse flick.
# Preserve sample positions so future movement cannot bridge an erased gap.
func erase_trail(a: Vector2, b: Vector2, radius: float, first: bool) -> bool:
	var bounds := Rect2(a, b - a).abs().grow(radius + 50.0)
	var changed := false
	for i in range(1, trail.size()):
		if surface[i] == Surface.GAP or not bounds.has_point(trail[i]): continue
		var points := Geometry2D.get_closest_points_between_segments(a, b, trail[i - 1], trail[i])
		if points[0].distance_squared_to(points[1]) > radius * radius: continue
		if first and not changed:
			_remember({"surface": surface.duplicate(), "discarded": _discarded})
		surface[i] = Surface.GAP
		changed = true
	return changed

func undo() -> bool:
	if _history.is_empty(): return false
	var change: Dictionary = _history.pop_back()
	if change.has("marks"): marks = change.marks
	elif change.has("lines"): lines = change.lines
	else:
		# Keep newly driven edges and never restore samples past the history limit.
		var shift: int = _discarded - change.discarded
		for i in range(1, change.surface.size() - shift):
			surface[i] = change.surface[i + shift]
	return true
