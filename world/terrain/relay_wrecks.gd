extends RefCounted
class_name RelayWrecks
## Cars whose drivers tried to cross the last stretch to a relay station. In the
## haze each is a dark bulk that hides what is behind it, and each shows what
## stopped it. They stand beside the way in, never on it. Coordinates are the
## site's, like those of RelayGrounds.
enum Story { FENCE, CRATER, BOGGED, ROLLED }
const VERSION := 1
const SECOND := 0.3 ## Walks of at least SECOND_ROOM metres where a second one failed as well.
const SECOND_ROOM := 80.0
const APART := 18.0
const TRIES := 24
const HALF := 1.15 ## A car on the ground is a capsule: half its middle line, and its radius.
const RADIUS := 1.25
const LANE := 2.5 ## Metres between a wreck and the middle of the ways the RV takes.
const ASIDE := Vector2(3.8, 10.0)
const MIDDLE := Vector2(0.22, 0.78) ## Share of the way in where they stand.
const KEPT := 7.5 ## Metres from a breach within which netting has to stay up.
const FIND := 0.35 ## Unburnt ones with something left beside them.

## {"at", "nose", "story", "lie", "sink", "pitch", "roll", "burnt", "tint", "loot"}; "loot" is a scene path or empty.
var items: Array[Dictionary] = []
var _grounds: RelayGrounds
var _from: Vector2
var _axis: Vector2
var _length := 0.0

func _init(grounds: RelayGrounds, wanted: bool) -> void:
	var site := grounds.site
	if site.walk <= 0.0: return
	_grounds = grounds
	_from = grounds.local(site.door_court)
	var end := grounds.local(site.connection)
	_axis = _from.direction_to(end)
	_length = _from.distance_to(end)
	var rng := site.rng("relay_wrecks", VERSION)
	var count: int = site.perimeter.get("wrecks", 0 if not wanted else 2 if rng.randf() < SECOND and _length >= SECOND_ROOM else 1)
	for i in count: _leave(rng)
	_grounds = null # The grounds hold these wrecks.

func _leave(rng: RandomNumberGenerator) -> void:
	# What stopped a car is best seen where there is something to run into.
	var stories := [Story.FENCE, Story.CRATER] if rng.randf() < 0.5 else [Story.CRATER, Story.FENCE]
	var plain := [Story.BOGGED, Story.ROLLED] if rng.randf() < 0.65 else [Story.ROLLED, Story.BOGGED]
	stories = stories + plain if rng.randf() < 0.75 else plain + stories
	for story: Story in stories:
		if items.any(func(other: Dictionary) -> bool: return other.story == story): continue
		for attempt in TRIES:
			var item := _try(rng, story)
			if item.is_empty(): break
			if not _fits(item): continue
			if story == Story.FENCE: _grounds.remains.pieces[item.piece].mesh = &"chainlink_down_0"
			_dress(rng, item)
			items.append(item)
			return

func _try(rng: RandomNumberGenerator, story: Story) -> Dictionary:
	var hand := -1.0 if rng.randf() < 0.5 else 1.0
	var item := {"story": story, "lie": RoadWreck.Lie.WHEELS, "sink": 0.0, "pitch": 0.0, "roll": 0.0,
		"nose": (-_axis).rotated(rng.randf_range(-0.5, 0.5)),
		"at": _from + _axis * _length * rng.randf_range(MIDDLE.x, MIDDLE.y) + _axis.orthogonal() * hand * rng.randf_range(ASIDE.x, ASIDE.y)}
	match story:
		Story.FENCE:
			# It took one span down and hangs on it.
			var spans := []
			for i in _grounds.remains.pieces.size():
				var piece := _grounds.remains.pieces[i]
				if piece.mesh not in [&"chainlink_0", &"chainlink_1", &"chainlink_2"]: continue
				if absf((piece.to - piece.from).normalized().dot(_axis)) > 0.5: continue # Along the side of the lot.
				spans.append(i)
			if spans.is_empty(): return {}
			item.piece = spans[rng.randi_range(0, spans.size() - 1)]
			var span := _grounds.remains.pieces[item.piece]
			var through: Vector2 = (span.to - span.from).normalized().orthogonal()
			if through.dot(_axis) > 0.0: through = -through
			item.nose = through.rotated(rng.randf_range(-0.08, 0.08))
			item.at = span.from.lerp(span.to, 0.5) + item.nose * rng.randf_range(-0.4, 1.0)
		Story.CRATER:
			var craters := _grounds.front.craters
			if craters.is_empty(): return {}
			item.at = craters[rng.randi_range(0, craters.size() - 1)] - item.nose * (StrikeCrater.MOUTH + 1.5)
			item.sink = 0.12
			item.pitch = rng.randf_range(0.1, 0.16)
		Story.BOGGED:
			var deep := _grounds.bare_at(item.at)
			item.sink = rng.randf_range(0.5, 0.75) if deep else rng.randf_range(0.24, 0.36)
			item.pitch = rng.randf_range(0.06, 0.14) if deep else rng.randf_range(0.03, 0.08)
			item.roll = rng.randf_range(-0.12, 0.12)
		Story.ROLLED:
			item.nose = _axis.rotated(rng.randf_range(-PI, PI))
			item.lie = RoadWreck.Lie.ROOF if rng.randf() < 0.5 else RoadWreck.Lie.SIDE
	return item

func _dress(rng: RandomNumberGenerator, item: Dictionary) -> void:
	item.burnt = rng.randf() < (0.75 if item.story == Story.CRATER else 0.12)
	item.tint = RoadBlockades.PAINT[rng.randi_range(0, RoadBlockades.PAINT.size() - 1)]
	var find: bool = rng.randf() < Difficulty.loot_chance(FIND) and not item.burnt
	var prize := RoadBlockades.LOOT[rng.randi_range(0, RoadBlockades.LOOT.size() - 1)]
	item.loot = ""
	item.loot_at = item.at
	for hand: float in [1.0, -1.0]:
		var beside: Vector2 = item.at + item.nose.orthogonal() * hand * (RADIUS + 0.8)
		if not find or RelayFront._near(_grounds.front.mines, beside, 2.0) or _grounds.line.clearance(beside) < 1.5: continue
		item.loot = prize
		item.loot_at = beside

## Whether a car stands clear of the ways in, what is live and everything solid.
func _fits(item: Dictionary) -> bool:
	var a: Vector2 = item.at - item.nose * HALF
	var b: Vector2 = item.at + item.nose * HALF
	var along: float = (item.at - _from).dot(_axis)
	if along < _length * 0.15 or along > _length * 0.85 or absf((item.at - _from).cross(_axis)) > 15.0: return false
	if _apart(a, b, PackedVector2Array([_from, _from + _axis * _length])) < RADIUS + LANE: return false
	var remains := _grounds.remains
	var front := _grounds.front
	if front.way.size() > 1 and _apart(a, b, front.way) < RADIUS + LANE: return false
	for p: Vector2 in [a, item.at, b]:
		if _grounds.gap(p) < RADIUS + 1.5 or _grounds.line.clearance(p) < RADIUS + 0.8: return false
		if front.distance(p) < RelayFront.LIP + RADIUS or RelayFront._near(front.mines, p, RADIUS + 1.2) or _grounds.covered(p, RADIUS): return false
		if item.story != Story.CRATER and RelayFront._near(front.craters, p, StrikeCrater.REACH + RADIUS): return false
		if item.story != Story.FENCE and remains.clearance(p) < RADIUS + 0.6: return false
		for breach in remains.breaches:
			if p.distance_to(breach) < (KEPT if item.story == Story.FENCE else RelayRemains.BREACH_CLEAR + RADIUS + 1.0): return false
		for hedgehog in remains.hedgehogs:
			if p.distance_to(hedgehog.at) < RADIUS + 1.8: return false
	return items.all(func(other: Dictionary) -> bool: return item.at.distance_to(other.at) > APART)

static func _apart(a: Vector2, b: Vector2, path: PackedVector2Array) -> float:
	var best := INF
	for i in path.size() - 1:
		var pair := Geometry2D.get_closest_points_between_segments(a, b, path[i], path[i + 1])
		best = minf(best, pair[0].distance_to(pair[1]))
	return best

## Metres from the nearest car's side.
func clearance(at: Vector2) -> float:
	var best := INF
	for item in items: best = minf(best, at.distance_to(Geometry2D.get_closest_point_to_segment(at, item.at - item.nose * HALF, item.at + item.nose * HALF)) - RADIUS)
	return best

func blocks(at: Vector2, radius: float) -> bool:
	return clearance(at) < 0.6 + radius

## Worker half: joins the tile's other wrecks and loose items, which the road's
## own builder makes. Every tile around one leaves it the same room.
static func plan_tile(field: WorldField, key: Vector2i, grid: TerrainGrid, grounds: RelayGrounds, claims: Array) -> Dictionary:
	var result := {"wrecks": [], "loot": []}
	var bounds := field.tiles.rect(key, field.profile)
	for i in grounds.wrecks.items.size():
		var item := grounds.wrecks.items[i]
		var p := grounds.world(item.at)
		if not bounds.grow(6.0).has_point(p): continue
		var nose := grounds.world(item.at + item.nose) - p
		for step: float in [-1.6, 0.0, 1.6]: claims.append(Vector3(p.x + nose.x * step, p.y + nose.y * step, RADIUS + 0.3))
		if not bounds.has_point(p) or not grid.probe(p.x, p.y) or grid.wet or grid.edge < 4.0: continue
		var level := func(at: Vector2) -> float:
			return grid.height if bounds.has_point(at) and grid.probe(at.x, at.y) else field.height_at(at.x, at.y)
		var size := RoadWreck.outline(RoadWreck.Kind.CAR, item.lie)
		var side := Vector2(nose.y, -nose.x)
		var heights: Array[float] = []
		for offset: Vector2 in [nose * size.y * 0.32, -nose * size.y * 0.32, side * size.x * 0.4, -side * size.x * 0.4]: heights.append(level.call(p + offset))
		var z := Vector3(nose.x * size.y * 0.64, heights[0] - heights[1], nose.y * size.y * 0.64).normalized()
		var x := Vector3(side.x * size.x * 0.8, heights[2] - heights[3], side.y * size.x * 0.8).normalized()
		var y := z.cross(x).normalized()
		var basis := Basis(y.cross(z).normalized(), y, z) * Basis(Vector3.RIGHT, item.pitch) * Basis(Vector3.BACK, item.roll)
		var height := (heights[0] + heights[1] + heights[2] + heights[3]) * 0.25 + 0.03
		var id := "%s:wreck:%d" % [grounds.site.id, i]
		result.wrecks.append({"id": id, "kind": RoadWreck.Kind.CAR, "scene": RoadWreck.SCENES[RoadWreck.Kind.CAR], "lie": item.lie,
			"burnt": item.burnt, "tint": item.tint, "stuck": item.sink > 0.0, "transform": Transform3D(basis, Vector3(p.x, height - item.sink, p.y))})
		if item.loot.is_empty(): continue
		var q := grounds.world(item.loot_at)
		result.loot.append({"id": id + ":loot", "scene": item.loot, "transform": Transform3D(Basis(Vector3.UP, i + item.at.x), Vector3(q.x, level.call(q) + 0.45, q.y))})
	return result
