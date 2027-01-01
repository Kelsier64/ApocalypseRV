extends RefCounted
class_name RegionalRoads
## One bounded, immutable plan. No generated surface or neighbour's road
## plan is consulted here. A border arm is provisional until both sides fit.
const Access := PoiDefinition.Access
const Kind := OpenRoad.Kind
const SIDES := [Vector2i.RIGHT, Vector2i.UP, Vector2i.LEFT, Vector2i.DOWN]
const CLEAR := 18.0
const LEAD := 40.0
const GRID := 54.0
const LANES := 7
const JOIN_STEP := 5
## Keep an interior join even when the outpost is close.
const MIN_LINK := (2 * JOIN_STEP + 1) * OpenRoad.STEP
var sites: Array[SitePlan] = []
var local: Array[OpenRoad] = []
var arms: Dictionary[Vector2i, OpenRoad] = {}
var _lots: Array[SitePlan]
var _area: Rect2
var _world: WorldField
var _key: Vector2i

func build(world: WorldField, key: Vector2i, lots: Array[SitePlan]) -> void:
	_world = world
	_key = key
	_lots = lots
	var regions := world.regions
	var region := regions.plan(key)
	var size := Vector2.ONE * regions.profile.region_size
	_area = Rect2(regions.center(key) - size * 0.5, size)
	var tier := Kind.TRUNK if region.access == RegionPlanner.Access.TRUNK else Kind.COUNTY
	var pending: Array[SitePlan] = []
	for lot in lots:
		if lot.access == Access.WILD or lot.access == Access.FIXED:
			sites.append(lot)
		else:
			pending.append(lot)
	if region.relay:
		# Both ends are protected before any optional lot is placed.
		var a: SitePlan = pending.pop_front()
		var b: SitePlan = pending.pop_front()
		var road := OpenRoad.new(a.id + "/" + b.id, tier)
		road.broken_start = a.walk > 0.0
		road.line(a.connection, b.connection)
		road.levels.resize(road.points.size())
		road.levels.fill(region.grade)
		local.append(road)
		sites.append_array([a, b])
	pending.sort_custom(_before)
	if local.is_empty() and not pending.is_empty():
		# The trunk keeps its terminus on the origin clearing's north side.
		# Garage worlds put the apron there. No building is needed to route it.
		var first: SitePlan = null if key == Vector2i.ZERO else pending.pop_front()
		var start := first.connection if first else Vector2.UP * POIConfig.definition(&"starting_shelter").site_bounds.end.z
		var heading := first.front if first else Vector2.UP
		var grade := first.building.origin.y if first else region.grade
		for other in pending:
			var rank := Kind.DIRT if other.access == Access.SPUR or (first and first.access == Access.SPUR) else tier
			var link := _route((first.id if first else "opening") + "/" + other.id, rank, start, heading,
				grade, other.connection, other.front, other.building.origin.y)
			if link == null: continue
			local.append(link)
			if first: sites.append(first)
			sites.append(other)
			break
	for lot in pending:
		if lot in sites: continue
		var rank := Kind.DIRT if lot.access == Access.SPUR else Kind.COUNTY
		var link := _join(lot.id, rank, lot.connection, lot.front, lot.building.origin.y)
		if link != null:
			local.append(link)
			sites.append(lot)
	if not local.is_empty():
		for step: Vector2i in SIDES:
			var neighbour := regions.plan(key + step)
			if neighbour.access == RegionPlanner.Access.WILDERNESS: continue
			var rank := Kind.TRUNK if tier == Kind.TRUNK and neighbour.access == RegionPlanner.Access.TRUNK else Kind.COUNTY
			var arm := _exit(neighbour.key, rank)
			if arm != null: arms[neighbour.key] = arm
	# Keep the site planner's stable order, including anchors before wild lots.
	var accepted := sites
	sites = []
	for lot in lots:
		if lot in accepted: sites.append(lot)
	_world = null
	_lots = []

static func _before(a: SitePlan, b: SitePlan) -> bool:
	if a.access != b.access: return a.access == Access.ROADSIDE
	return a.id < b.id

## Both regions score exactly the same passes, in the same order.
func _exit(other: Vector2i, rank: OpenRoad.Kind) -> OpenRoad:
	var a := _world.regions.center(_key)
	var b := _world.regions.center(other)
	var axis := Vector2.RIGHT if a.x == b.x else Vector2.DOWN
	var middle := (a + b) * 0.5
	var best := INF
	var point := Vector2.ZERO
	var level := 0.0
	for index in range(-5, 6):
		var p := middle + axis * (index * _area.size.x * 0.065)
		var h := _world.raw_height(p.x, p.y)
		if h < WorldField.RIVER_LEVEL + 1.0: continue
		var normal := axis.orthogonal() * LEAD
		var left := _world.raw_height(p.x - normal.x, p.y - normal.y)
		var right := _world.raw_height(p.x + normal.x, p.y + normal.y)
		var cost := absf(left - h) + absf(right - h) + 0.18 * h + 0.13 * absi(index)
		if cost < best:
			best = cost
			point = p
			level = h
	if not is_finite(best): return null
	return _join("exit:%s/%s" % [_key, other], rank, point, b.direction_to(a), level)

## Join an existing link at an interior point, never move its profile.
func _join(id: String, tier: OpenRoad.Kind, start: Vector2, heading: Vector2, height: float) -> OpenRoad:
	var choices: Array = []
	for road in local:
		if road.kind == Kind.DIRT and tier != Kind.DIRT and local.size() > 1: continue
		for i in range(JOIN_STEP, road.points.size() - JOIN_STEP, JOIN_STEP):
			if not road.clear_of_crossings(road.along[i], 32.0): continue
			var p := road.points[i]
			var tangent := road.points[i-1].direction_to(road.points[i+1])
			var cost := start.distance_to(p) + 80.0 * absf(tangent.dot(start.direction_to(p)))
			choices.append([cost, p, road.levels[i]])
	choices.sort_custom(func(a, b): return a[0] < b[0])
	for i in mini(choices.size(), 3):
		var item: Array = choices[i]
		var branch := _route(id, tier, start, heading, height, item[1], Vector2.ZERO, item[2])
		if branch != null: return branch
	return null

func _free(p: Vector2, finish: Vector2, border: bool) -> bool:
	if not _area.grow(-CLEAR).has_point(p) and not border: return false
	for lot in _lots:
		if lot.distance_to(p) < CLEAR or lot.walk_distance(p) < CLEAR: return false
	for road in local:
		if not road.bounds.grow(CLEAR).has_point(p): continue
		for i in range(0, road.points.size(), 2):
			if p.distance_squared_to(road.points[i]) < CLEAR * CLEAR and p.distance_squared_to(finish) > 32.0 ** 2: return false
	for road in arms.values():
		if not road.bounds.grow(CLEAR).has_point(p): continue
		for i in range(0, road.points.size(), 2):
			if p.distance_squared_to(road.points[i]) < CLEAR * CLEAR: return false
	return true

func _route(id: String, tier: OpenRoad.Kind, a: Vector2, front: Vector2, ha: float,
		b: Vector2, back: Vector2, hb: float) -> OpenRoad:
	var lead := 88.0 if tier == Kind.TRUNK else LEAD
	var start := a + front * lead
	var end := b + back * lead
	if start.distance_to(end) < 45.0: return null
	for attempt in 2:
		var controls := _corridor(start, end, b, attempt)
		if controls.is_empty(): continue
		# Round hairpins outside a yard before entering the search grid.
		var hairpin := front.dot(start.direction_to(end)) < 0.06
		if hairpin:
			var turn := front.orthogonal()
			if turn.dot(end - start) < 0: turn = -turn
			if controls.size() > 4: controls.remove_at(1)
			controls.insert(1, start + turn * lead * 1.4)
			if controls.size() > 4:
				controls[2] = controls[2].lerp(controls[1] - front * lead, 0.85)
		controls.insert(0, a)
		if back != Vector2.ZERO: controls.append(b)
		for i in range(3 if hairpin else 2, controls.size() - 1):
			var u := controls[i-1].direction_to(controls[i])
			var v := controls[i].direction_to(controls[i+1])
			if u.dot(v) < 0.6:
				controls[i] = controls[i].lerp(controls[i-1].lerp(controls[i+1], 0.5), 0.22)
		var road := OpenRoad.new(id, tier)
		road.smooth(controls)
		if not _valid(road, b, id.begins_with("exit:")): continue
		if road.grade(_world, ha, hb): return road
	return null

func _valid(road: OpenRoad, finish: Vector2, border: bool) -> bool:
	for i in range(1, road.points.size() - 1):
		var p := road.points[i]
		if road.along[i] > 21.0 and road.along[-1] - road.along[i] > 21.0:
			if not _free(p, finish, false): return false
		elif border and road.along[i] < 21.0 and not _free(p, finish, true): return false
		var u := p - road.points[i-1]
		var v := road.points[i+1] - p
		if absf(u.angle_to(v)) * OpenRoad.RADIUS[road.kind] > (u.length() + v.length()) * 0.5: return false
	return true

## A directed grid perpendicular to the chord. Each row holds seven possible
## offsets. Costs prefer moderate grades and short, shallow channel crossings.
func _corridor(a: Vector2, b: Vector2, finish: Vector2, attempt: int) -> PackedVector2Array:
	var n := maxi(2, roundi(a.distance_to(b) / GRID))
	var side := a.direction_to(b).orthogonal() * (36.0 if attempt == 0 else 56.0)
	var mid := LANES >> 1
	var previous := PackedFloat32Array()
	var heights := PackedFloat32Array()
	var parents := PackedInt32Array()
	parents.resize((n + 1) * LANES)
	for row in range(n + 1):
		var center := a.lerp(b, float(row) / n)
		var costs := PackedFloat32Array()
		var levels := PackedFloat32Array()
		costs.resize(LANES)
		levels.resize(LANES)
		costs.fill(INF)
		for j in LANES:
			if (row == 0 or row == n) and j != mid: continue
			var p := center + side * (j - mid)
			if row < n and not _free(p, finish, false): continue
			var h := _world.raw_height(p.x, p.y)
			levels[j] = h
			if row == 0:
				costs[j] = 0.0
				continue
			var penalty := maxf(0.0, WorldField.RIVER_LEVEL + 0.7 - h) * (20.0 if attempt == 0 else 85.0)
			for k in range(maxi(0, j-1), mini(LANES, j+2)):
				if not is_finite(previous[k]): continue
				var climb := absf(h - heights[k])
				var cost := previous[k] + penalty + climb * climb + absi(k-j) * 13.0 + absi(j-mid)
				if cost < costs[j]:
					costs[j] = cost
					parents[row * LANES + j] = k
		previous = costs
		heights = levels
	var path := PackedVector2Array()
	if not is_finite(previous[mid]): return path
	var lane := mid
	path.resize(n + 1)
	for row in range(n, -1, -1):
		path[row] = a.lerp(b, float(row) / n) + side * (lane - mid)
		lane = parents[row * LANES + lane]
	return path
