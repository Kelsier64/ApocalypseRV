extends RefCounted
class_name RelayGrounds
## What stays open around one relay station: the building, a turning court at
## the door and either a connected drive or a separate roadside turning area.
## Local coordinates are the site's: x along the facade, y (Vector2) out of the
## door.

## Clear radius in front of the door, enough for the RV to turn around.
const COURT := 15.0
const COURT_OFFSET := COURT + 4.0
const DRIVE := 8.0
## Distance from the station within which its reserved ground may be planted.
const REACH := SitePlanner.MAX_WALK + RegionPlanner.RELAY_RADIUS
const YARD_REACH := 150.0
## Facade cassettes, piers and ground equipment project this far off the mass.
const SUNK := 3.0 ## Sand inside the walls lies at most this far under the floor.
const FACADE := 2.4
## Clear strip in front of the door, spanning the portal.
const PORTAL := Vector2(14.0, 16.0)
## Right-hand limit, from the middle of the door, of the way in that growth
## over a dead station's door must leave open.
const PATH_RIGHT := 1.0
const COVER := Vector2(4.5, 7.0) ## Radii of the stands of tall grass.
const COVER_SPACING := 45.0
const COVER_EDGE := 1.2 ## Most their ragged edge reaches beyond the radius.
## Same prevailing wind as the drifts at tree roots.
const WIND := Vector2(0.83, 0.56)

var site: SitePlan
var plan: Dictionary
## Which kinds of obstacle the seed deals this walk.
var mix: RelayMix
## Middle of the door on the front face of the building.
var door: Vector2
var court: Vector2
## Fence and obstacles left around the station.
var remains: RelayRemains
var line: RelayLine
var front: RelayFront
var wrecks: RelayWrecks
var barren := false ## Most of the walk runs over sand or ash.
## Stands of grass taller than a person beside the way to a dead station, when dealt, as
## (x, y, radius). Giants walk there, so somewhere has to hide a person. A
## staged scene may grow or drop them at any station with a walk.
var cover: Array[Vector3] = []
var _passage: Transform3D
var _passage_extents: Vector3
var _walls: Array[Rect2] = []
var _rounds: Array[Vector3] = [] ## Round and polygonal bodies as (x, y, radius).
var _overhead: Array[Rect2] = [] ## Decks and heads that trees must not grow into.
var _bare := Callable() ## Only while the walk is laid out.

## A station that starts the run abandoned is a ruin, with heaps against its walls.
## `bare` tells for a world point whether its soil is too loose for grass.
func _init(data: SitePlan, abandoned := false, bare := Callable()) -> void:
	site = data
	_bare = bare
	plan = MegashelterPlan.generate(site.spawn_data().seed, null, -1, abandoned)
	door = Vector2(plan.access_point.x, float(plan.depth) * 0.5)
	court = door + Vector2(0, COURT_OFFSET)
	if site.walk > 0.0:
		var mid := site.door_court.lerp(site.connection, 0.5)
		var axis := site.connection - site.door_court
		_passage = Transform3D(Basis.looking_at(Vector3(axis.x, 0, axis.y)),
			Vector3(mid.x, site.building.origin.y, mid.y) + ForestStands.PLAYER_CENTRE)
		_passage_extents = ForestStands.PLAYER_EXTENTS + Vector3.BACK * (axis.length() * 0.5)
	_walls.assign(plan.footprint)
	_rounds.assign(plan.rounds)
	_overhead.assign(plan.overhead)
	barren = _barren()
	mix = RelayMix.new(site, abandoned, barren)
	line = RelayLine.new(self)
	front = RelayFront.new(self)
	remains = RelayRemains.new(self)
	if mix.has(RelayMix.Kind.GRASS): _grow_cover()
	front.lay(self)
	# A kind that found no place leaves a walk short, and a wreck fits nearly anywhere.
	wrecks = RelayWrecks.new(self, mix.has(RelayMix.Kind.WRECK) or carried().size() < RelayMix.LEAST)
	_bare = Callable() # It holds the world field, which holds these grounds.

func bare_at(at: Vector2) -> bool:
	return _bare.is_valid() and _bare.call(world(at))

## Whether most of the walk runs over sand or ash.
func _barren() -> bool:
	if site.walk <= 0.0: return false
	var bare := 0
	for i in 5: bare += int(bare_at(local(site.door_court.lerp(site.connection, 0.2 + i * 0.15))))
	return bare > 2

## The kinds of obstacle that found a place on the walk.
func carried() -> Array[RelayMix.Kind]:
	var result: Array[RelayMix.Kind] = []
	if site.walk <= 0.0: return result
	if not line.poles.is_empty(): result.append(RelayMix.Kind.LINE)
	if not front.runs.is_empty(): result.append(RelayMix.Kind.FRONT)
	if remains.breaches.size() > RelayRemains.BREACH: result.append(RelayMix.Kind.FENCE)
	if not cover.is_empty(): result.append(RelayMix.Kind.GRASS)
	if wrecks != null and not wrecks.items.is_empty(): result.append(RelayMix.Kind.WRECK)
	return result

func _grow_cover() -> void:
	var rng := site.rng("relay_cover", 1)
	var from := local(site.door_court)
	var to := local(site.connection)
	var length := from.distance_to(to)
	var out := from.direction_to(to).orthogonal() * (-1.0 if rng.randf() < 0.5 else 1.0)
	var count := clampi(roundi((length - COURT) / COVER_SPACING), 1, 4)
	for i in count:
		for attempt in 8:
			var radius := rng.randf_range(COVER.x, COVER.y)
			var along := lerpf(COURT, length - COURT * 0.5, (i + rng.randf_range(0.2, 0.8)) / count)
			var at := from.move_toward(to, along) + out * (radius + rng.randf_range(2.0, 5.0))
			if gap(at) < radius * 0.7 or front.distance(at) < RelayFront.LIP + 1.0 or bare_at(at): continue
			# Nothing that hurts may hide in it.
			if Array(line.live).any(func(point: Vector2) -> bool: return at.distance_to(point) < radius + 2.0): continue
			cover.append(Vector3(at.x, at.y, radius))
			break
		out = -out

## Whether a stand of tall grass comes this near.
func covered(at: Vector2, margin: float) -> bool:
	return cover.any(func(stand: Vector3) -> bool: return at.distance_to(Vector2(stand.x, stand.y)) < stand.z * COVER_EDGE + margin)

func local(point: Vector2) -> Vector2:
	var delta := point - Vector2(site.building.origin.x, site.building.origin.z)
	return Vector2(delta.dot(site.right), delta.dot(site.front))

func world(at: Vector2) -> Vector2:
	return Vector2(site.building.origin.x, site.building.origin.z) + site.right * at.x + site.front * at.y

## Metres from the facade; negative inside the building.
func wall(at: Vector2) -> float:
	var best := INF
	for rect in _walls: best = minf(best, _outside(rect, at))
	for body in _rounds: best = minf(best, at.distance_to(Vector2(body.x, body.y)) - body.z)
	return best - FACADE

## Metres from the paved court and drive; negative on them.
func paving(at: Vector2) -> float:
	var portal := _outside(Rect2(door.x - PORTAL.x * 0.5, door.y, PORTAL.x, PORTAL.y), at)
	var apron := minf(at.distance_to(court) - COURT, portal)
	if site.walk > 0.0: return apron
	var exit := Vector2(0, site.footprint.end.y)
	var drive := at.distance_to(Geometry2D.get_closest_point_to_segment(at, court, exit)) - DRIVE * 0.5
	return minf(apron, drive)

func turnaround(point: Vector2) -> float:
	return point.distance_to(site.parking) - COURT if site.walk > 0.0 else INF

## Restore ordinary wet-soil response between the two firm turning areas.
func soil_weight(point: Vector2) -> float:
	var side := site.walk_distance(point)
	if side >= RegionPlanner.CORRIDOR_RADIUS: return 0.0
	var end := minf(point.distance_to(site.door_court) - COURT, turnaround(point))
	return smoothstep(0.0, 5.0, end) * (1.0 - smoothstep(DRIVE, RegionPlanner.CORRIDOR_RADIUS, side))

## Metres from anything that stays open; negative inside it.
func gap(at: Vector2) -> float:
	return minf(minf(wall(at), paving(at)), turnaround(world(at)))

func fits(point: Vector2, margin: float, wall_margin: float) -> bool:
	if turnaround(point) < margin: return false
	var at := local(point)
	return paving(at) >= margin and wall(at) >= wall_margin

## Check the actual leaning trunk against a standing player swept along
## the gap. Small plants and breakable shrubs can grow across that line.
func blocks_walk(tree: Dictionary) -> bool:
	var at := local(Vector2(tree.point.x, tree.point.z))
	if remains.blocks_breach(at, tree.radius) or line.blocks(at, tree.radius) or front.blocks(at, tree.radius) or wrecks.blocks(at, tree.radius): return true
	if site.walk <= 0.0: return false
	# The way in rises and falls: hold the sweep at the height of the tree's own ground.
	var sweep := _passage
	sweep.origin.y = tree.point.y + ForestStands.PLAYER_CENTRE.y
	return ForestStands.trunk_overlaps(tree, sweep, _passage_extents)

## Young growth against the walls and under an overhang, full-sized forest further out.
func vigor(point: Vector2) -> float:
	for roof in _overhead:
		if _outside(roof, local(point)) < 3.0: return 0.42
	return lerpf(0.42, 1.0, smoothstep(4.0, 15.0, wall(local(point))))

## Extra undergrowth that hides the clearing even where the biome is bare.
func thicket(at: Vector2) -> float:
	return maxf(1.0 - smoothstep(6.0, 28.0, wall(at)), 0.75 * (1.0 - smoothstep(1.0, 14.0, paving(at))))

## Height of the sand lying against a station on open sand, in metres. Deepest
## on the lee side of the walls, thinning out over the edges of the paving.
func drift(at: Vector2, abandoned: bool) -> float:
	var beside := wall(at)
	var open := paving(at)
	if beside > 14.0 and open > 14.0: return 0.0
	var phase := float(int(plan.seed) % 628) * 0.01
	var ripple := 0.5 + 0.28 * sin(at.x * 0.21 + phase) + 0.22 * sin(at.y * 0.27 - at.x * 0.08 + phase * 2.3)
	var lee := (site.right * at.x + site.front * at.y).normalized().dot(WIND)
	var crest := (1.1 + 2.7 * ripple) * lerpf(0.6, 1.0, smoothstep(-0.6, 0.6, lee))
	var height := crest * (1.0 - smoothstep(-FACADE, 1.0 + crest * 2.7, beside)) * smoothstep(0.0, 6.0, open)
	var cover := smoothstep(-4.5, 0.5, open) * (1.0 - smoothstep(4.0, 14.0, open))
	height += cover * ripple * (0.24 if abandoned else 0.15)
	if abandoned:
		# Banked over the right half of the door, clear of PATH_RIGHT.
		var bank := (at - door - Vector2(6.0, 5.5)) / Vector2(4.0, 5.0)
		height += 1.3 * (1.0 - smoothstep(0.0, 1.0, bank.length()))
	# The lattice of the terrain is coarse, so the sand falls below the floors inside the walls.
	return maxf(height * minf((_within(at, beside + FACADE) - 0.8) / 1.0, 1.0), -SUNK)

## Metres outside the walls, or minus the way out through all of them: masses that
## touch make one room inside.
func _within(at: Vector2, outside: float) -> float:
	if outside > 0.0: return outside
	var least := INF
	for way: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN, Vector2.UP]:
		var p := at
		for hop in 12:
			var next := p
			for rect in _walls:
				if not rect.has_point(p): continue
				var far := rect.end if way.x + way.y > 0.0 else rect.position
				var edge := Vector2(far.x if way.x != 0.0 else p.x, far.y if way.y != 0.0 else p.y)
				if edge.distance_to(at) > next.distance_to(at): next = edge
			for body in _rounds:
				var off := p - Vector2(body.x, body.y)
				if off.length() >= body.z: continue
				var along := off.dot(way)
				var edge := p + way * (sqrt(along * along - off.length_squared() + body.z * body.z) - along)
				if edge.distance_to(at) > next.distance_to(at): next = edge
			if next == p: break
			p = next + way * 0.01
		least = minf(least, p.distance_to(at))
	return -least

static func _outside(rect: Rect2, at: Vector2) -> float:
	var delta := (at - rect.get_center()).abs() - rect.size * 0.5
	return maxf(delta.x, delta.y) if maxf(delta.x, delta.y) <= 0.0 else delta.max(Vector2.ZERO).length()
