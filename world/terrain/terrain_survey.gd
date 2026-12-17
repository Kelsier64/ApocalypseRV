extends RefCounted
## An observation contains ground samples only. Never send the working height
## grid, site plans or the unobserved side of a ridge to a tablet.
const STEP := 5
const NEAR := 20
const RANGE := 300
const TILE := 16
enum Cover { GROUND, WOODS, WATER, ROAD }

static func sample(field: OpenWorldField, cell: Vector2i) -> Vector2:
	var p := Vector2(cell * STEP)
	var surface := field.surface(p.x, p.y)
	var road: Dictionary = surface.road
	var height: float = surface.height
	if road.distance <= road.width * 0.5 and road.get("trace", 1.0) >= OpenRoad.BROKEN_TRACE:
		if road.crossing >= OpenRoad.Crossing.CULVERT: height = maxf(height, road.height)
		if height >= surface.water_height: return Vector2(height, Cover.ROAD)
	if surface.water_height > height: return Vector2(surface.water_height, Cover.WATER)
	var forest := not bool(surface.reserved) and field.stand(p) > 0.55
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

static func observe(field: OpenWorldField, roof: Vector3, active: bool) -> Dictionary:
	var point := Vector2(roof.x, roof.z)
	var origin := Vector2i((point / STEP).round())
	var radius := RANGE if active else NEAR
	var extent := ceili(float(radius) / STEP)
	var grid := {}
	for y in range(-extent, extent + 1):
		for x in range(-extent, extent + 1):
			var cell := origin + Vector2i(x, y)
			if point.distance_squared_to(Vector2(cell * STEP)) <= radius * radius:
				grid[cell] = sample(field, cell)
	var result := {}
	for cell: Vector2i in grid:
		if not visible(grid, origin, cell, roof.y): continue
		var tile := Vector2i((Vector2(cell) / TILE).floor())
		if not result.has(tile): result[tile] = {}
		result[tile][cell] = grid[cell]
	return result

# Published tiles are immutable. Out-of-range tablets retain the old edition
# without copying the entire trip for each radio sample.
static func combine(previous: Dictionary, update: Dictionary) -> Dictionary:
	var next := previous.duplicate()
	for tile in update:
		var cells: Dictionary = previous.get(tile, {}).duplicate()
		cells.merge(update[tile], true)
		next[tile] = cells
	return next
