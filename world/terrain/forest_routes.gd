extends RegionalRoads
## Optional dirt routes run after both halves of every border exit are known.
## This short-lived planner owns its own arrays. Never mutate a shared network.
const Use := OpenRoad.Use
const SPACING := 54.0
var _rng: RandomNumberGenerator
var _ports: Array[Dictionary] = []

func extend(world: WorldField, key: Vector2i, net: RegionalRoads, roads: Array[OpenRoad]) -> void:
	_world = world
	_key = key
	_lots = net.sites
	_area = Rect2(world.regions.center(key), Vector2.ZERO).grow(world.profile.region_size * 0.5)
	_rng = world.regions.rng(key, "forest_routes")
	local = roads
	# A branch joins an earlier link at its final sample. Follow those parents
	# to compare the proposed shortcut with the existing drive, in metres.
	var parents := {}
	for road in local:
		for i in range(7, road.points.size() - 7, 6):
			if not road.clear_of_crossings(road.along[i], SPACING): continue
			var p := road.points[i]
			if not _area.grow(-SPACING).has_point(p): continue
			var clear := true
			for other in local:
				if road == other: continue
				if minf(p.distance_to(other.points[0]), p.distance_to(other.points[-1])) < SPACING:
					clear = false
					break
			if not clear: continue
			var path := {road: Vector2(road.along[i], 0.0)}
			var at := road
			while parents.has(at.points[-1]):
				var parent: Array = parents[at.points[-1]]
				var prev: Vector2 = path[at]
				path[parent[0]] = Vector2(parent[1], prev.y + at.along[-1] - prev.x)
				at = parent[0]
			_ports.append({"road": road, "p": p, "h": road.levels[i], "path": path,
				"side": road.points[i-1].direction_to(road.points[i+1]).orthogonal()})
		for i in range(1, road.points.size()-1):
			parents[road.points[i]] = [road, road.along[i]]
	if _ports.is_empty(): return
	var joined := _shortcut()
	if not joined: joined = _loop()
	_trail(0)
	if not joined: _trail(1)

func _drive(a: Dictionary, b: Dictionary) -> float:
	for road: OpenRoad in a.path:
		if b.path.has(road):
			var u: Vector2 = a.path[road]
			var v: Vector2 = b.path[road]
			return absf(u.x - v.x) + u.y + v.y
	return 0.0

func _shortcut() -> bool:
	var choices := []
	for i in _ports.size():
		var a := _ports[i]
		for j in range(i+1, _ports.size()):
			var b := _ports[j]
			var d: float = a.p.distance_to(b.p)
			if d < 150.0 or d > 520.0: continue
			var chord: Vector2 = a.p.direction_to(b.p)
			if absf(chord.dot(a.side)) < 0.58 or absf(chord.dot(b.side)) < 0.58: continue
			var drive := _drive(a, b)
			if d < drive * 0.78: choices.append([drive - d, a, b, drive])
	choices.sort_custom(func(a, b): return a[0] > b[0])
	for index in mini(choices.size(), 12):
		var choice: Array = choices[index]
		var a: Dictionary = choice[1]
		var b: Dictionary = choice[2]
		var chord: Vector2 = a.p.direction_to(b.p)
		var front: Vector2 = a.side * signf(chord.dot(a.side))
		var back: Vector2 = b.side * signf(-chord.dot(b.side))
		var road := _route(_id("shortcut"), Kind.DIRT, a.p, front, a.h, b.p, back, b.h)
		if road and road.along[-1] < choice[3] * 0.85 and _accept(road, Use.SHORTCUT): return true
	return false

func _loop() -> bool:
	var choices := []
	for i in _ports.size():
		var a := _ports[i]
		for j in range(i+1, _ports.size()):
			var b := _ports[j]
			if a.road != b.road: break
			var d: float = a.p.distance_to(b.p)
			if d < 145.0 or d > 305.0 or a.side.dot(b.side) < 0.6: continue
			for sign_value in [-1.0, 1.0]:
				var depth := _rng.randf_range(90.0, 175.0) * float(sign_value)
				var u: Vector2 = a.p + a.side * depth
				var v: Vector2 = b.p + b.side * depth * _rng.randf_range(0.7, 1.2)
				if not _free(u, b.p, false) or not _free(v, b.p, false): continue
				var mid: Vector2 = u.lerp(v, 0.5) + a.side * depth * _rng.randf_range(0.12, 0.55)
				choices.append([_score(mid, (a.h + b.h) * 0.5), a, b, u, mid, v])
	choices.sort_custom(func(a, b): return a[0] > b[0])
	for i in mini(choices.size(), 12):
		var c: Array = choices[i]
		var road := OpenRoad.new(_id("loop"), Kind.DIRT)
		road.smooth([c[1].p, c[3], c[4], c[5], c[2].p])
		if _valid(road, c[2].p, false) and road.grade(_world, c[1].h, c[2].h) and _accept(road, Use.LOOP): return true
	return false

## Prefer wooded ground and dry banks without cutting across steep ridges.
func _score(p: Vector2, h: float) -> float:
	var s := _world.terrain(p)
	return _world.stand(p) + 0.55 * (1.0 - smoothstep(12.0, 100.0, s.valley)) - absf(s.height - h) * 0.045 + _rng.randf() * 0.5

func _trail(slot: int) -> void:
	var choices := []
	for a in _ports:
		for side in [-1.0, 1.0]:
			var dir: Vector2 = a.side * side
			var length := _rng.randf_range(165.0, 305.0)
			var end: Vector2 = a.p + dir.rotated(_rng.randf_range(-0.75, 0.75)) * length
			if not _area.grow(-40.0).has_point(end) or not _free(end, Vector2.INF, false): continue
			var h := _world.raw_height(end.x, end.y)
			if h < WorldField.RIVER_LEVEL + 1.0: continue
			choices.append([_score(end, a.h), a, dir, end, h])
	choices.sort_custom(func(a, b): return a[0] > b[0])
	for i in mini(choices.size(), 12):
		var c: Array = choices[i]
		var a: Dictionary = c[1]
		var road := _route(_id("trail%d" % slot), Kind.DIRT, a.p, c[2], a.h, c[3], Vector2.ZERO, c[4])
		if not road or not road.crossings.is_empty(): continue
		if _free(road.points[-3], Vector2.INF, false) and _accept(road, Use.TRAIL): return

func _id(label: String) -> String:
	return "forest:%d,%d:%s" % [_key.x, _key.y, label]

func _accept(road: OpenRoad, use: OpenRoad.Use) -> bool:
	for p in road.points:
		if not _area.grow(-CLEAR).has_point(p): return false
		for lot in _lots:
			if lot.distance_to(p) < CLEAR or lot.walk_distance(p) < CLEAR: return false
	for span in road.crossings:
		if span.kind >= OpenRoad.Crossing.CULVERT: return false
	road.use = use
	local.append(road)
	_ports = _ports.filter(func(port):
		return minf(port.p.distance_to(road.points[0]), port.p.distance_to(road.points[-1])) >= SPACING)
	return true
