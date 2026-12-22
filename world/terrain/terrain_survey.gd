extends RefCounted
## An observation contains ground samples only. Never send the working height
## grid, site plans or the unobserved side of a ridge to a tablet.
const STEP := 5
const NEAR := 20
const RANGE := 300
const TILE := 16
enum Cover { GROUND, WOODS, WATER, ROAD }

static func sample(field: WorldField, cell: Vector2i) -> Vector2:
	var p := Vector2(cell * STEP)
	var surface := field.surface(p.x, p.y)
	var road: Dictionary = surface.road
	var height: float = surface.height
	if road.distance <= road.width * 0.5 and road.get("trace", 1.0) >= OpenRoad.BROKEN_TRACE:
		if road.crossing >= OpenRoad.Crossing.CULVERT: height = maxf(height, road.height)
		if height >= surface.water_height: return Vector2(height, Cover.ROAD)
	if surface.water_height > height: return Vector2(surface.water_height, Cover.WATER)
	var forest: bool = (not surface.reserved or surface.get("overgrown", false)) and field.stand(p) > 0.55
	return Vector2(height, Cover.WOODS if forest else Cover.GROUND)

static func visible(grid: Dictionary, origin: Vector2i, target: Vector2i, eye: float) -> bool:
	var d := target - origin
	var steps := maxi(absi(d.x), absi(d.y))
	var end: float = grid[target].x
	for i in range(1, steps):
		var t := float(i) / steps
		var cell := origin + Vector2i((Vector2(d) * t).round())
		if grid[cell].x > lerpf(eye, end, t): return false
	return true

# One queue per paid scan. The worker owns the height grid and gives up each
# finished ring. An empty ring still advances the sweep behind an occluding ridge.
class Sweep:
	var _mutex := Mutex.new()
	var _rings: Array[Dictionary] = []
	var _cancelled := false

	func submit(tiles: Dictionary) -> bool:
		_mutex.lock()
		var accepted := not _cancelled
		if accepted: _rings.append(tiles)
		_mutex.unlock()
		return accepted

	func take() -> Variant:
		_mutex.lock()
		var ring: Variant = _rings.pop_front()
		_mutex.unlock()
		return ring

	func cancel() -> void:
		_mutex.lock()
		_cancelled = true
		_mutex.unlock()

static func observe(field: WorldField, roof: Vector3, active: bool, sweep: Sweep = null) -> Dictionary:
	var point := Vector2(roof.x, roof.z)
	var origin := Vector2i((point / STEP).round())
	var radius := RANGE if active else NEAR
	var extent := ceili(float(radius) / STEP)
	var rings: Array[Array] = []
	for i in extent: rings.append([])
	for y in range(-extent, extent + 1):
		for x in range(-extent, extent + 1):
			var cell := origin + Vector2i(x, y)
			var distance := point.distance_to(Vector2(cell * STEP))
			if distance <= radius:
				rings[maxi(0, ceili(distance / STEP) - 1)].append(cell)
	var grid := {}
	var result := {}
	for ring in rings:
		# Every intervening sightline sample is in this ring or a nearer one.
		for cell: Vector2i in ring:
			grid[cell] = sample(field, cell)
		for cell: Vector2i in ring:
			if not visible(grid, origin, cell, roof.y): continue
			var tile := Vector2i((Vector2(cell) / TILE).floor())
			if not result.has(tile): result[tile] = {}
			result[tile][cell] = grid[cell]
		if sweep:
			if not sweep.submit(result): break
			result = {}
	return result

# Published tiles are immutable. Out-of-range tablets retain the old edition
# without copying the entire trip for each radio sample.
static func combine(previous: Dictionary, update: Dictionary) -> Dictionary:
	# Repeated observations must not invalidate the map's unchanged tiles.
	var next := previous
	for tile in update:
		var block: Dictionary = previous.get(tile, {})
		var cells := block
		var samples: Dictionary = update[tile]
		for cell in samples:
			if block.get(cell) == samples[cell]: continue
			if is_same(cells, block): cells = block.duplicate()
			cells[cell] = samples[cell]
		if is_same(cells, block): continue
		if is_same(next, previous): next = previous.duplicate()
		next[tile] = cells
	return next
