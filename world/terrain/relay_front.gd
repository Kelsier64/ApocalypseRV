extends RefCounted
class_name RelayFront
## The old line some relay stations held across a long way in: a caved-in trench
## along it, one that crosses it, mines on the open ground and the craters of the
## shelling that ended it. Walking on top means watching for mines; the trench
## holds none, hides a crouching person and stops the blast of a near miss, but
## shows nothing beyond its next bend. Where poles stand beside the way in, the
## long trench runs on the other side and the second one passes between them.
## Coordinates are the site's, like those of RelayGrounds.
const VERSION := 2
const LONG := 95.0 ## Shortest walk with room for it.
const DEPTH := 1.7
const FLOOR := 0.8 ## Half widths of the floor and of the mouth.
const LIP := 3.6
const BERM := 0.55 ## Spoil thrown up on both sides.
const REACH := 7.2 ## The spoil has run out this far from the middle.
const RAMP := 6.0 ## The ends have fallen in over this length.
const BESIDE := Vector2(11.5, 15.0) ## The long trench's distance from the middle of the way in.
const BEND := Vector2(9.0, 14.0)
const CROSS := 3.6 ## Half width of the filled stretch the RV drives over.
const CROSS_FADE := 4.5
const LANE := 17.0 ## Half width of the ground that follows the walk's profile, so trench walls keep their slope.
const PER_MINE := 7.0 ## Metres of way in for each mine.
const MINES := Vector2i(7, 20)
const SAFE := 2.7 ## Metres mines keep from one winding way that crosses every breach and the filled stretch.
const CLEAR_OF_WIRE := 2.2 ## Metres the way without mines swings out past a live wire.
const ROOM := 1.7 ## Metres anything solid keeps from that way.
const MINE_CLEAR := 0.9
const CRATERS := Vector2i(4, 8) ## Before uneven ground rules some out.
const LINE_CLEAR := 1.0 ## Between the lip of a trench and a pole or a wire on the ground.
const TRIES := 40
const CRATER_CLEAR := 11.0 ## From a trench, so nobody takes a drawn hollow for cover.

## Middle lines. The first runs beside the way in, the second crosses it from there.
var runs: Array[PackedVector2Array] = []
var cross := -1.0 ## Metres along the way in where the second one crosses.
var filled := Vector2.INF ## Middle of the filled stretch.
var side := 1.0
var way := PackedVector2Array() ## The way without mines, from the court to the road's end.
var mines := PackedVector2Array()
var craters := PackedVector2Array()
var timber: Array[Dictionary] = [] ## {"mesh", "at", "along", "wall"}: boards on the floor and what held the walls.
var _bounds: Array[Rect2] = []
var _lengths := PackedFloat32Array()
var _fills: Array = [] ## Per run: [metres along it, half width] of stretches that fell in.
var _from: Vector2
var _axis: Vector2
var _length := 0.0
var _joint := 0
var _rng: RandomNumberGenerator

func _init(grounds: RelayGrounds) -> void:
	var site := grounds.site
	if site.walk <= 0.0: return
	_from = grounds.local(site.door_court)
	var end := grounds.local(site.connection)
	_axis = _from.direction_to(end)
	_length = _from.distance_to(end)
	_rng = site.rng("relay_front", VERSION)
	if not grounds.mix.has(RelayMix.Kind.FRONT): return
	for attempt in TRIES:
		if _dig(grounds): return

func _at(along: float, aside: float) -> Vector2:
	return _from + _axis * along + _axis.orthogonal() * side * aside

func _dig(grounds: RelayGrounds) -> bool:
	var line := grounds.line
	var poles := not line.poles.is_empty()
	side = -line.side if poles else -1.0 if _rng.randf() < 0.5 else 1.0
	var first := RelayGrounds.COURT + 11.0
	var last := _length - RelayGrounds.COURT - 11.0
	cross = lerpf(first, last, _rng.randf_range(0.2, 0.8) if poles else _rng.randf_range(0.35, 0.65))
	var beside := PackedVector2Array()
	var out := _rng.randf() < 0.5
	var along := first
	var joint := -1
	while along <= last:
		if joint < 0 and along >= cross - BEND.x * 0.5:
			cross = along
			joint = beside.size()
		beside.append(_at(along, BESIDE.y if out else BESIDE.x))
		out = not out
		along += _rng.randf_range(BEND.x, BEND.y)
	if joint < 0 or beside.size() < 3: return false
	_joint = joint
	var over := PackedVector2Array([beside[joint]])
	filled = _at(cross + _rng.randf_range(-1.5, 1.5), _rng.randf_range(-1.5, 1.5))
	over.append(filled)
	var far := _rng.randf_range(12.0, 16.0)
	over.append(_at(cross + _rng.randf_range(-4.0, 4.0), -far * 0.55 - 2.0))
	over.append(_at(cross + _rng.randf_range(-5.0, 5.0), -far))
	if poles:
		for i in over.size() - 1:
			for step in 13:
				if line.clearance(over[i].lerp(over[i + 1], step / 12.0)) < LIP + LINE_CLEAR: return false
	for run: PackedVector2Array in [beside, over]:
		runs.append(run)
		var box := Rect2(run[0], Vector2.ZERO)
		var total := 0.0
		for i in run.size():
			box = box.expand(run[i])
			if i > 0: total += run[i].distance_to(run[i - 1])
		_bounds.append(box.grow(REACH))
		_lengths.append(total)
	# The long one has caved in somewhere away from the junction as well.
	var place := _lengths[0] * (0.25 if joint > beside.size() / 2 else 0.75)
	_fills = [[place, 0.6], [over[0].distance_to(filled), CROSS]]
	_board()
	return true

func _board() -> void:
	for i in runs.size():
		var run := runs[i]
		var past := 0.0
		for j in run.size() - 1:
			var length := run[j].distance_to(run[j + 1])
			var along := run[j].direction_to(run[j + 1])
			var t := 1.6
			while t < length - 1.0:
				var rolls := [_rng.randf(), _rng.randf(), _rng.randf(), _rng.randi_range(0, 2)]
				var at := run[j] + along * t
				if _open(i, past + t) > 0.85:
					if rolls[0] < 0.6: timber.append({"mesh": StringName("boards_%d" % rolls[3]), "at": at + along.orthogonal() * (rolls[2] - 0.5) * 0.3, "along": along, "wall": 0.0})
					# The junction's corner has no wall to hold.
					if rolls[1] < 0.5 and (i == 0 or t > LIP + 1.0) and (i == 1 or at.distance_to(run[_joint]) > LIP + 2.0):
						var hand := 1.0 if rolls[2] < 0.5 else -1.0
						timber.append({"mesh": StringName("wall_%d" % rolls[3]), "at": at + along.orthogonal() * hand * (FLOOR + 0.15), "along": along, "wall": hand})
				t += TrenchMeshes.LENGTH + 0.25
			past += length

## Metres the trenches change the ground by; 0 beyond their spoil.
func dig(at: Vector2) -> float:
	var near := INF
	var share := 0.0
	for i in runs.size():
		if not _bounds[i].has_point(at): continue
		var run := runs[i]
		var along := 0.0
		for j in run.size() - 1:
			var length := run[j].distance_to(run[j + 1])
			var t := clampf((at - run[j]).dot(run[j + 1] - run[j]) / (length * length), 0.0, 1.0)
			var d := at.distance_to(run[j].lerp(run[j + 1], t))
			if d < near and d < REACH:
				near = d
				share = _open(i, along + t * length)
			along += length
	if near >= REACH: return 0.0
	return shape(near) * share

## How far a trench is still open at a point along it, 0 to 1.
func _open(run: int, along: float) -> float:
	var open := smoothstep(0.0, RAMP, _lengths[run] - along)
	if run == 0: open *= smoothstep(0.0, RAMP, along)
	var fill: Array = _fills[run]
	return open * lerpf(0.35 if run == 0 else 0.06, 1.0, smoothstep(fill[1], fill[1] + CROSS_FADE, absf(along - fill[0])))

static func shape(distance: float) -> float:
	if distance <= LIP: return lerpf(-DEPTH, BERM, clampf((distance - FLOOR) / (LIP - FLOOR), 0.0, 1.0))
	return BERM * (1.0 - smoothstep(LIP + 0.4, REACH, distance))

## Metres from the middle of the nearest trench.
func distance(at: Vector2) -> float:
	var best := INF
	for run in runs:
		for i in run.size() - 1: best = minf(best, at.distance_to(Geometry2D.get_closest_point_to_segment(at, run[i], run[i + 1])))
	return best

## Mines and craters come last, around everything else on the way in.
func lay(grounds: RelayGrounds) -> void:
	if runs.is_empty(): return
	_wind(grounds)
	var hedgehogs := grounds.remains.hedgehogs
	hedgehogs.assign(hedgehogs.filter(func(item: Dictionary) -> bool: return _off_way(item.at) > ROOM + PerimeterMeshes.BEAM * 0.5))
	var first := RelayGrounds.COURT + 6.0
	var last := _length - 12.0
	for i in _rng.randi_range(CRATERS.x, CRATERS.y):
		for attempt in 16:
			var at := _at(_rng.randf_range(first, last), _rng.randf_range(-19.0, 19.0))
			if grounds.gap(at) < StrikeCrater.REACH + 1.0 or distance(at) < CRATER_CLEAR or grounds.remains.clearance(at) < StrikeCrater.REACH + 0.6 or grounds.line.clearance(at) < StrikeCrater.REACH + 0.6: continue
			if _near(craters, at, StrikeCrater.REACH * 2.0) or grounds.covered(at, StrikeCrater.REACH): continue
			if grounds.remains.hedgehogs.any(func(item: Dictionary) -> bool: return at.distance_to(item.at) < StrikeCrater.REACH + 1.0): continue
			craters.append(at)
			break
	var count := clampi(roundi((last - first) / PER_MINE), MINES.x, MINES.y)
	for i in count:
		for attempt in 16:
			# A pair watches the filled stretch.
			var at := _at(_rng.randf_range(first, last), _rng.randf_range(-9.0, 9.0))
			if i < 2: at = filled + _axis * (_rng.randf_range(5.5, 8.0) * (1.0 if i == 0 else -1.0)) + _axis.orthogonal() * _rng.randf_range(-5.0, 5.0)
			if grounds.gap(at) < 2.5 or distance(at) < LIP + 0.5 or grounds.remains.clearance(at) < 1.0 or grounds.line.clearance(at) < 2.0: continue
			if _off_way(at) < SAFE or _near(mines, at, 3.2) or _near(craters, at, StrikeCrater.REACH + 0.6) or grounds.covered(at, 1.5): continue
			if grounds.remains.hedgehogs.any(func(item: Dictionary) -> bool: return at.distance_to(item.at) < 2.0): continue
			mines.append(at)
			break

## Winds from the court to the road's end, off the straight line where nothing holds it.
func _wind(grounds: RelayGrounds) -> void:
	var places: Array[Vector2] = [Vector2(cross, (filled - _from).dot(_axis.orthogonal() * side))]
	var breaches := grounds.remains.breaches
	for i in range(0, breaches.size() - 1, RelayRemains.BREACH):
		var middle := breaches[i].lerp(breaches[i + 1], 0.5) - _from
		places.append(Vector2(middle.dot(_axis), middle.dot(_axis.orthogonal() * side)))
	# Past the live wire on the side of the long trench, where no pole stands.
	var line := grounds.line
	for i in range(0, line.live.size(), 4): places.append(Vector2((line.live[i] - _from).dot(_axis), CLEAR_OF_WIRE))
	places.append(Vector2.ZERO)
	places.append(Vector2(_length, 0.0))
	places.sort()
	var poles := not line.poles.is_empty()
	var turn := -1.0 if _rng.randf() < 0.5 and not poles else 1.0
	for i in places.size():
		if i > 0:
			var count := floori((places[i].x - places[i - 1].x) / 22.0)
			for j in range(1, count + 1):
				var t := j / float(count + 1)
				way.append(_at(lerpf(places[i - 1].x, places[i].x, t), lerpf(places[i - 1].y, places[i].y, t) + turn * _rng.randf_range(2.5, 4.5)))
				if not poles: turn = -turn
		way.append(_at(places[i].x, places[i].y))

func _off_way(at: Vector2) -> float:
	var best := INF
	for i in way.size() - 1: best = minf(best, at.distance_to(Geometry2D.get_closest_point_to_segment(at, way[i], way[i + 1])))
	return best

static func _near(points: PackedVector2Array, at: Vector2, reach: float) -> bool:
	for point in points:
		if at.distance_to(point) < reach: return true
	return false

## Trunks keep off the old field of fire around a trench, a mine and a crater.
func blocks(at: Vector2, radius: float) -> bool:
	if runs.is_empty(): return false
	return distance(at) < REACH + radius or _off_way(at) < ROOM + radius or _near(mines, at, MINE_CLEAR + radius) or _near(craters, at, StrikeCrater.CREST + radius)

static func build(chunk: ChunkGenerator, planned: Dictionary, gradual: bool) -> void:
	if planned.is_empty(): return
	MineField.build(chunk, planned.mines)
	for id: StringName in planned.timber: ForestScenery.batch(chunk, "Trench_%s" % id, TrenchMeshes.mesh(id), planned.timber[id])
	for item: Dictionary in planned.craters:
		if gradual and chunk.slice_exhausted(): await chunk._pause()
		var crater := StrikeCrater.new()
		crater.name = "OldCrater"
		crater.build(item.seed, item.at, false, false, func(x: float, z: float) -> Array:
			if chunk.grid.probe(x, z): return [chunk.grid.height, chunk.grid.normal]
			return [chunk.field.height_at(x, z), Vector3.UP])
		crater.weather(item.bare)
		chunk.add_child(crater)

## A drawn crater needs ground without a fold, or its hem stands clear of it.
static func _even(grid: TerrainGrid, p: Vector2) -> bool:
	grid.probe(p.x, p.y)
	var middle := grid.height
	for i in 6:
		var out := Vector2.from_angle(i * PI / 6.0) * StrikeCrater.REACH
		var sum := 0.0
		for q: Vector2 in [p + out, p - out]:
			if not grid.probe(q.x, q.y): return false
			sum += grid.height
		if absf(sum * 0.5 - middle) > 0.16: return false
	return true

## Worker half: the mines and craters this tile owns.
static func plan_tile(field: WorldField, key: Vector2i, grid: TerrainGrid, grounds: RelayGrounds, claims: Array) -> Dictionary:
	var front := grounds.front
	var result := {"mines": [], "craters": [], "timber": {}}
	var bounds := field.tiles.rect(key, field.profile)
	for i in front.mines.size():
		var p := grounds.world(front.mines[i])
		if not bounds.has_point(p) or not grid.probe(p.x, p.y) or grid.wet or grid.edge < 4.0: continue
		var up := grid.normal
		var right := up.cross(Vector3.FORWARD).normalized()
		result.mines.append({"bare": ScatterScenery.bare_soil(field, p), "id": "%s:%d" % [grounds.site.id, i], "pose": Transform3D(Basis(right, up, right.cross(up)).rotated(up, i * 2.4), Vector3(p.x, grid.height, p.y))})
		claims.append(Vector3(p.x, p.y, MINE_CLEAR))
	for item in front.timber:
		var p := grounds.world(item.at)
		if not bounds.has_point(p) or grid.wet or not grid.probe(p.x, p.y): continue
		var ahead := grounds.world(item.at + item.along) - p
		var here := Vector3(p.x, grid.height, p.y)
		var tip := p + ahead * TrenchMeshes.LENGTH * 0.5
		var tail := p - ahead * TrenchMeshes.LENGTH * 0.5
		var rise := field.height_at(tip.x, tip.y) - field.height_at(tail.x, tail.y)
		if absf(rise) > 1.0: continue
		var z := Vector3(ahead.x, rise / TrenchMeshes.LENGTH, ahead.y).normalized()
		# A wall piece leans on the side its trench wall rises towards.
		var x := Vector3.UP.cross(z).normalized()
		var aside := grounds.world(item.at + item.along.orthogonal() * item.wall) - p
		if item.wall != 0.0 and x.dot(Vector3(aside.x, 0, aside.y)) < 0.0:
			z = -z
			x = -x
		if not result.timber.has(item.mesh): result.timber[item.mesh] = []
		result.timber[item.mesh].append(Transform3D(Basis(x, z.cross(x), z), here + Vector3.UP * 0.03))
	for i in front.craters.size():
		var p := grounds.world(front.craters[i])
		# The whole scorched ring rests on this tile's own ground.
		if not bounds.grow(-StrikeCrater.SOOT).has_point(p) or not grid.probe(p.x, p.y) or grid.wet or grid.edge < StrikeCrater.SOOT: continue
		if not _even(grid, p): continue
		result.craters.append({"at": p, "bare": ScatterScenery.bare_soil(field, p), "seed": ("%s:crater:%d" % [grounds.site.id, i]).hash()})
		claims.append(Vector3(p.x, p.y, StrikeCrater.CREST))
	return result
