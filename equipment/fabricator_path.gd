extends RefCounted
## Timed nozzle-tip positions, including travel, lift and dwell. All units are metres and seconds.
const Slice = preload("res://equipment/fabricator_slice.gd")
const PERIMETER_SPEED := 0.9
const INFILL_SPEED := 1.6
const TRAVEL_SPEED := 3.0
const LIFT_SPEED := 0.6
const ACCEL := 14.0
const LAYER_HEIGHT := .03
const MIN_LAYER_TIME := .8
const START_DWELL := .04
const PARK := Vector2(.54, .55)
const RAILS := [Vector2(-PARK.x, -PARK.y), Vector2(PARK.x, -PARK.y), PARK, Vector2(-PARK.x, PARK.y)]
enum Kind { LIFT, TRAVEL, PERIMETER, INFILL }

class Move:
	var start: Vector3
	var end: Vector3
	var kind: Kind
	var time: float
	var duration: float
	var peak: float
	var ramp: float

	func _init(a: Vector3, b: Vector3, type: Kind, speed: float, at: float) -> void:
		start = a
		end = b
		kind = type
		time = at
		var distance := a.distance_to(b)
		peak = minf(speed, sqrt(distance * ACCEL))
		ramp = peak / ACCEL
		duration = ramp + distance / peak

	func sample(elapsed: float) -> Vector3:
		var t := clampf(elapsed - time, 0, duration)
		var dir := start.direction_to(end)
		if t < ramp: return start + dir * (.5 * ACCEL * t * t)
		var left := duration - t
		if left < ramp: return end - dir * (.5 * ACCEL * left * left)
		return start + dir * (peak * (t - .5 * ramp))

class Layer:
	var moves: Array[Move] = []
	var cursor: Vector3
	var time := 0.0
	var budget := INF
	## Outline position, as a fraction of the layer's total outline length, where the next layer resumes.
	var resume := 0.0
	## Share of this layer's outline length traced as perimeter.
	var traced := 0.0
	var outline_done := false
	var full := false

	## Furthest distance a move from rest to rest covers in seconds at this cruise speed.
	static func reach(seconds: float, speed: float) -> float:
		if seconds <= 0: return 0.0
		if seconds <= 2.0 * speed / ACCEL: return ACCEL * seconds * seconds * .25
		return (seconds - speed / ACCEL) * speed

	## Moves toward point within the time budget. A move that does not fit is cut
	## short so the layer ends exactly on time; returns the distance covered.
	func advance(point: Vector3, kind: Kind, speed: float) -> float:
		var distance := cursor.distance_to(point)
		if distance < 1e-6: return 0.0
		if full: return 0.0
		var move := Move.new(cursor, point, kind, speed, time)
		if time + move.duration <= budget:
			moves.append(move)
			time += move.duration
			cursor = point
			return distance
		full = true
		var partial := minf(distance, reach(budget - time, speed) * .999)
		if partial < 1e-4: return 0.0
		move = Move.new(cursor, cursor.move_toward(point, partial), kind, speed, time)
		moves.append(move)
		time += move.duration
		cursor = move.end
		return partial

	func stroke(point: Vector2, kind: Kind, speed: float) -> float:
		return advance(Vector3(point.x, cursor.y, point.y), kind, speed)

var layers: Array[Layer] = []
var layer_seconds: float
var start: Vector3
var _task := -1

func _init(preview: Node3D, bounds: AABB, duration: float, parked_tip: float) -> void:
	start = Vector3(PARK.x, parked_tip, PARK.y)
	var slices := Slice.new(preview, bounds)
	_task = WorkerThreadPool.add_task(_build.bind(slices, bounds, duration), true, "Fabricator slices")

func finish_build() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1

## Recipe time is fixed and speeds are fixed, so the path adapts: fewer, thicker
## layers for short jobs; each layer traces outline first and fills only with time
## left; an outline cut short resumes on the next layer at the same arc fraction.
func _build(slices: Slice, bounds: AABB, duration: float) -> void:
	slices.prepare()
	var count := clampi(ceili(bounds.size.y / LAYER_HEIGHT), 1, maxi(1, floori(duration / MIN_LAYER_TIME)))
	layer_seconds = duration / count
	var band := bounds.size.y / count
	var cursor := start
	var resume := 0.0
	layers.clear()
	for k in count:
		var bottom := bounds.position.y + band * k
		var direction: Vector2 = [Vector2.RIGHT, Vector2.DOWN, Vector2(1, 1).normalized()][k % 3]
		# Slice the middle of the band for its shape, but hold the tip at the band's
		# top so the rising reveal never passes the nozzle.
		var layer := _plan_layer(slices, cursor, bottom + .5 * band, maxf(start.y, bottom + band), band, direction, START_DWELL if k == 0 else 0.0, resume)
		layers.append(layer)
		cursor = layer.cursor
		resume = layer.resume

func _plan_layer(slices: Slice, cursor: Vector3, slice_y: float, tip_y: float, band: float, direction: Vector2, at: float, resume: float) -> Layer:
	var contours := slices.contours(slice_y)
	# A plane through a bevel or tread can miss; look within the band before calling it a gap.
	for shift: float in [-.25 * band, .25 * band]:
		if not contours.is_empty(): break
		contours = slices.contours(slice_y + shift)
	var outlines: Array[PackedVector2Array] = []
	var infill_region: Array[PackedVector2Array] = []
	for loop in contours:
		var closed := loop.duplicate()
		closed.append(loop[0])
		var inside := true
		for p in loop:
			if absf(p.x) > PARK.x or absf(p.y) > PARK.y:
				inside = false
				break
		if inside:
			outlines.append(closed)
			infill_region.append(loop)
		else:
			# Clip the actual outline as an open toolpath. Closing the clipped
			# solid here would invent a perimeter along the rail stop.
			outlines.append_array(Geometry2D.intersect_polyline_with_polygon(closed, RAILS))
			infill_region.append_array(Geometry2D.intersect_polygons(loop, RAILS))
	var layer := Layer.new()
	layer.cursor = cursor
	layer.time = at
	layer.budget = layer_seconds
	layer.resume = resume
	layer.advance(Vector3(cursor.x, tip_y, cursor.z), Kind.LIFT, LIFT_SPEED)
	_outline(layer, _order(outlines))
	if layer.outline_done: _fill(layer, infill_region, direction)
	return layer

## Fixed order around the footprint, so the outline fraction carried between layers
## walks the whole shape as the layers go by.
static func _order(loops: Array[PackedVector2Array]) -> Array[PackedVector2Array]:
	var center := Vector2.ZERO
	var count := 0
	for loop in loops:
		for p in loop:
			center += p
			count += 1
	if count == 0: return loops
	center /= count
	var keyed := []
	for loop in loops:
		var mid := Vector2.ZERO
		for p in loop: mid += p
		mid /= loop.size()
		keyed.append([(mid - center).angle() if not mid.is_equal_approx(center) else -PI, loop])
	keyed.sort_custom(func(a, b): return a[0] < b[0])
	var ordered: Array[PackedVector2Array] = []
	for entry in keyed: ordered.append(entry[1])
	return ordered

static func _outline(layer: Layer, loops: Array[PackedVector2Array]) -> void:
	var lengths := PackedFloat64Array()
	var total := 0.0
	for loop in loops:
		var length := 0.0
		for j in range(1, loop.size()): length += loop[j - 1].distance_to(loop[j])
		lengths.append(length)
		total += length
	if total < 1e-6:
		layer.outline_done = true
		return
	# Locate the resume point: loop index and arc offset within it.
	var origin := fposmod(layer.resume, 1.0) * total
	var i := 0
	var offset := origin
	while i < loops.size() - 1 and offset >= lengths[i]:
		offset -= lengths[i]
		i += 1
	var traced := 0.0
	var visits := 0
	while traced < total - 1e-6 and not layer.full:
		var loop := loops[i]
		var limit := minf(lengths[i], offset + total - traced)
		var along := 0.0
		var entered := false
		for j in range(1, loop.size()):
			var a := loop[j - 1]
			var b := loop[j]
			var length := a.distance_to(b)
			if along + length <= offset or length < 1e-9:
				along += length
				continue
			if not entered:
				layer.stroke(a.lerp(b, clampf((offset - along) / length, 0, 1)), Kind.TRAVEL, TRAVEL_SPEED)
				if layer.full: break
				entered = true
			var stop := minf(along + length, limit)
			var target := a.lerp(b, clampf((stop - along) / length, 0, 1))
			traced += layer.stroke(target, Kind.PERIMETER, PERIMETER_SPEED)
			along += length
			if layer.full or along >= limit: break
		i = (i + 1) % loops.size()
		offset = 0.0
		# One lap visits every loop once more than the start loop; rounding must not spin.
		visits += 1
		if visits > loops.size(): break
	layer.traced = traced / total
	layer.outline_done = traced >= total - 1e-4
	layer.resume = fposmod((origin + traced) / total, 1.0)

func _fill(layer: Layer, contours: Array[PackedVector2Array], direction: Vector2) -> void:
	if contours.is_empty() or layer.time >= layer_seconds: return
	var normal := direction.orthogonal()
	var low := INF
	var high := -INF
	for loop in contours:
		for p in loop:
			low = minf(low, normal.dot(p))
			high = maxf(high, normal.dot(p))
	# Try progressively wider spacing. Clip every scanline by even/odd intersection
	# across the combined outer and hole contours; separate runs require travel.
	var rows := maxi(1, ceili((high - low) / Slice.CELL))
	while rows > 0:
		var fill := Layer.new()
		fill.cursor = layer.cursor
		fill.time = layer.time
		var reverse := false
		for row in rows:
			var offset := lerpf(low, high, (row + .5) / rows)
			var hits := PackedFloat64Array()
			for loop in contours:
				var a := loop[-1]
				for b in loop:
					var da := normal.dot(a)
					var db := normal.dot(b)
					if (da > offset) != (db > offset):
						hits.append(direction.dot(a.lerp(b, (offset - da) / (db - da))))
					a = b
			hits.sort()
			if hits.size() < 2: continue
			if fill.moves.is_empty():
				var along := direction.dot(Vector2(fill.cursor.x, fill.cursor.z))
				reverse = absf(hits[-1] - along) < absf(hits[0] - along)
			if reverse: hits.reverse()
			reverse = not reverse
			for i in range(0, hits.size() - 1, 2):
				fill.stroke(normal * offset + direction * hits[i], Kind.TRAVEL, TRAVEL_SPEED)
				fill.stroke(normal * offset + direction * hits[i + 1], Kind.INFILL, INFILL_SPEED)
			if fill.time > layer_seconds: break
		if fill.time <= layer_seconds and not fill.moves.is_empty():
			layer.moves.append_array(fill.moves)
			layer.time = fill.time
			layer.cursor = fill.cursor
			return
		rows = floori(rows * .7)

func sample(elapsed: float) -> Vector3:
	if elapsed <= START_DWELL: return start
	finish_build()
	var k := clampi(floori(elapsed / layer_seconds), 0, layers.size() - 1)
	var t := maxf(0, elapsed - k * layer_seconds)
	var layer := layers[k]
	for move in layer.moves:
		if t < move.time + move.duration: return move.sample(t)
	return layer.cursor
