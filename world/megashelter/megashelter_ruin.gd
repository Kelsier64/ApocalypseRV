extends RefCounted
class_name MegashelterRuin
## Large damage of a station that starts the run abandoned: where the building
## is broken open and where the debris lies. The seed rolls it once per station
## and repair never rebuilds it. MegashelterBreaks models what this decides.
## The mast, the station code, the entrance and the turning court stay whole.

## Share of ruins that lose a large part. The others only lose a corner or a bridge.
const HEAVY := 0.75
const FLOOR := MegashelterFamilies.FLOOR
## Roughness moves the broken edge this far either way, as a share of the bite.
const ROUGH := 0.23
const LOWEST := 7.5 ## Walls within reach of the ground stay whole.
const TIER := 1.15 ## Height of one step of a heap.

var plan: Dictionary
var rng: RandomNumberGenerator
var _bites: Array[Dictionary] = [] ## {at, size}
var _guarded: Array[AABB] = []
var _mast: Vector3

## Adds plan.ruin and the heaps' colliders and footprints. Runs before the
## ground equipment is placed, so that keeps clear of the heaps.
static func wreck(target: Dictionary) -> void:
	MegashelterRuin.new(target)

func _init(target: Dictionary) -> void:
	plan = target
	rng = MegashelterPlan._rng(plan.seed, "ruin")
	_mast = AntennaTower.spot(plan).origin
	_guarded = [AABB(_mast - Vector3(4.5, 10, 4.5), Vector3(9, 30, 9)),
		AABB(plan.code_point - Vector3(5.5, 2.4, 3), Vector3(11, 4.8, 4)),
		AABB(Vector3(plan.access_point.x - 7.0, 0, float(plan.depth) * 0.5 - 4.0), Vector3(14, 10, 12))]
	var heavy := rng.randf() < HEAVY
	plan.ruin = {"heavy": heavy, "bites": _bites, "heaps": [] as Array[Dictionary], "scree": [] as Array[Dictionary], "lost": {}}
	match MegashelterPlan.FAMILIES[plan.family]:
		&"stepped": _stepped(heavy)
		&"silo": _silo(heavy)
		&"flak": _flak(heavy)
		&"topheavy": _topheavy(heavy)
		&"twin": _twin(heavy)
	if _bites.is_empty(): _corners_fall(plan.volumes, heavy)
	for module: Dictionary in plan.modules:
		if module.kind == "roof_plant" and reach(_bites, MegashelterPlan.module_bounds(module)) < 1.0: plan.ruin.lost[module.id] = true

## Negative where material is missing; matches megashelter_bite.gdshaderinc.
const WHOLE := -1000.0 ## The floor of a bite that stops at none.
const TALL := 15.0 ## In a taller bite the next storey up would count as part of its floor.

static func distance(bites: Array[Dictionary], p: Vector3, phase := 0.0) -> float:
	var nearest := 1000.0
	var rough := 0.2 * fracture(p + Vector3.ONE * phase * 7.3)
	for bite in bites: nearest = minf(nearest, maxf(((p - bite.at) / bite.size).length() - 1.0 + rough, (bite.get("floor", WHOLE) - p.y) / minf(bite.size.y, TALL)))
	return nearest

static func fracture(p: Vector3) -> float:
	return 0.5 * _wave(p.dot(Vector3(0.071, 0.043, 0.037)) + 0.3) + 0.3 * _wave(p.dot(Vector3(-0.13, 0.11, 0.17)) + 0.1) \
		+ 0.2 * _wave(p.dot(Vector3(0.31, 0.27, -0.37))) + 0.12 * _wave(p.dot(Vector3(0.83, -0.71, 0.77)))

static func _wave(v: float) -> float:
	return absf(v - floorf(v) - 0.5) * 4.0 - 1.0

## Distance to the nearest part of a box, in bite radii. Above 1 + ROUGH the box is whole.
static func reach(bites: Array[Dictionary], box: AABB) -> float:
	var nearest := INF
	for bite in bites: nearest = minf(nearest, ((Vector3(bite.at).clamp(box.position, box.end) - bite.at) / bite.size).length())
	return nearest

## Whether one bite swallows a box completely.
static func swallows(bites: Array[Dictionary], box: AABB) -> bool:
	for bite in bites:
		var far: Vector3 = (box.position - bite.at).abs().max((box.end - bite.at).abs())
		if (far / Vector3(bite.size)).length() < 1.0 - ROUGH: return true
	return false

# --- Where each silhouette breaks -------------------------------------------

func _stepped(heavy: bool) -> void:
	# The front block loses the corner away from the door, low enough to see from the yard.
	var block: AABB = plan.volumes[0]
	var side := signf(block.get_center().x - plan.access_point.x)
	var corner := Vector3(block.end.x if side > 0.0 else block.position.x, block.end.y, block.end.z)
	if not heavy: # Below the roof: whoever fell into it there would not get out.
		_bite(corner - Vector3(0, 9.5, 0), Vector3(8, 6.5, 8), false, true)
		return
	if not _bite(corner + Vector3(side * 0.5, -5, -0.5), Vector3(13, 13.5, 13), true, true): return
	if rng.randf() > 0.8: return
	for fallen in _corners([plan.volumes[1]]):
		if _bite(fallen.at - Vector3(0, 2, 0), Vector3(8, 9, 8), false): return

func _silo(heavy: bool) -> void:
	# A front drum beside the entrance block bursts, over the storeys it shares with the block.
	var block: AABB = plan.volumes[0]
	var all := drums(plan)
	var front: Array[int] = []
	for index in all.size():
		if absf(absf(all[index].at.x - block.get_center().x) - MegashelterFamilies.SILO_BLOCK + 1.0 - StationLayout.inside(all[index].radius)) < 0.1 and all[index].at.y > block.get_center().z - 4.0: front.append(index)
	var chosen := front[rng.randi_range(0, front.size() - 1)]
	var drum := all[chosen]
	var r: float = drum.radius
	var out := signf(drum.at.x - block.get_center().x)
	if heavy:
		var at := Vector3(drum.at.x + out * r * 0.1, block.end.y - 8.5, drum.at.y + r * 0.85)
		if _bite(at, Vector3(r * 0.95, 9.0, r * 1.05), true, true): plan.ruin.burst = chosen
	else:
		_bite(Vector3(drum.at.x + out * r * 0.5, drum.height - 1.0, drum.at.y + r * 0.6), Vector3(r * 0.75, 7.0, r * 0.75), false, true)
		return
	# Another one loses its top.
	for other in all:
		if other == drum or Vector2(other.at.x, other.at.y).distance_to(Vector2(drum.at.x, drum.at.y)) < r * 1.5: continue
		if _bite(Vector3(other.at.x + signf(other.at.x - block.get_center().x) * r * 0.4, other.height + 1.0, other.at.y + 2.0), Vector3(r * 1.15, 9, r * 1.1), false): return

func _flak(heavy: bool) -> void:
	# One of the two front nests shears off with its corner of the deck.
	var nests: Array[Vector3] = []
	for module: Dictionary in plan.modules:
		if module.kind == "nest": nests.append(MegashelterPlan.module_bounds(module).get_center())
	nests.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.z > b.z + 0.1 or (absf(a.z - b.z) < 0.1 and a.x < b.x))
	nests.resize(2)
	if rng.randf() < 0.5: nests.reverse()
	for nest in nests:
		if not _bite(nest + Vector3(0, 0.5, 0), Vector3(14, 15, 14) if heavy else Vector3(10.5, 10.5, 10.5), heavy, true): continue
		if heavy and rng.randf() < 0.8:
			var crown: Array = plan.volumes.filter(func(volume: AABB) -> bool: return volume.position.y > 7.5 * FLOOR)
			for corner in _corners(crown):
				if corner.side * nest.x < 0.0 and _bite(corner.at - Vector3(0, 1, 0), Vector3(8, 9, 8), false): return
		return

func _topheavy(heavy: bool) -> void:
	# A front corner of the block hangs over nothing and comes down, on its lowest storeys,
	# which show best from the yard. The last mass up there is the stair house.
	var raised: Array = plan.volumes.filter(func(volume: AABB) -> bool: return volume.position.y > 0.01)
	var low: float = raised[0].position.y
	var head: AABB = raised[1] if raised.size() > 2 else raised[0] # The second of inverted steps reaches out over the first.
	var sides: Array[float] = [1.0, -1.0]
	if rng.randf() < 0.5: sides.reverse()
	# Never the end that rests on leaning legs.
	for module: Dictionary in plan.modules:
		if module.kind == "strut": sides = [-signf(MegashelterPlan.module_bounds(module).get_center().x)]
	for side in sides:
		var corner := Vector3(head.end.x if side > 0.0 else head.position.x, 0, head.end.z)
		if heavy and _bite(corner + Vector3(0, low + 8.0, 0), Vector3(16, 12, 16), true, true): return
		if not heavy and _bite(corner + Vector3(side * 2.0, head.position.y + 3.0, 2), Vector3(10, 10, 10), false, true): return

func _twin(heavy: bool) -> void:
	var bridges: Array[AABB] = []
	for volume: AABB in plan.volumes:
		if volume.position.y > 0.01 and volume.position.x == -12.0: bridges.append(volume)
	var bridge := bridges[rng.randi_range(0, bridges.size() - 1)]
	_bite(bridge.get_center() + Vector3(rng.randf_range(-2.5, 2.5), 0, 0), Vector3(6.6 if heavy else 5.4, bridge.size.y * 0.5 + 5.5, 14), false)
	# The bridge hangs far back, so the tower without the mast loses its outer
	# top corner too; in a light ruin that is what shows from the road.
	for tower: AABB in [plan.volumes[0], plan.volumes[1]]:
		if tower.grow(1.0).has_point(Vector3(_mast.x, tower.get_center().y, _mast.z)): continue
		var side := signf(tower.get_center().x)
		if heavy: _bite(Vector3(tower.get_center().x + side * tower.size.x * 0.4, tower.end.y - 3.0, tower.end.z - 3.0), Vector3(15, 20, 17), true, true)
		else: _bite(Vector3(tower.get_center().x + side * tower.size.x * 0.5, tower.end.y, tower.end.z), Vector3(9.5, 11, 9.5), false, true)
		return

func _corners_fall(volumes: Array, heavy: bool) -> void:
	var first := Vector3.INF
	for corner in _corners(volumes):
		var p: Vector3 = corner.at
		if first == Vector3.INF:
			var size := Vector3(13, minf(19, corner.tall * 0.42), 13) if heavy else Vector3(9.5, 11, 9.5)
			if not _bite(p - Vector3(corner.side, size.y * (0.3 if heavy else 0.0), 1), size, heavy, true): continue
			first = p
			if not heavy or rng.randf() > 0.8: return
		elif p.distance_to(first) > 22.0 and _bite(p - Vector3(0, 2, 0), Vector3(8, 9, 8), false): return

## Exposed top corners and front edges, those towards the road first.
func _corners(volumes: Array) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for volume: AABB in volumes:
		var spots: Array[Vector2] = [Vector2(1, 0), Vector2(-1, 0)]
		if volume.size.x >= 28.0: spots.append(Vector2(0, rng.randf_range(-0.3, 0.3)))
		for spot in spots:
			var side := spot.x
			var p := Vector3(volume.get_center().x + volume.size.x * (side * 0.5 + spot.y), volume.end.y, volume.end.z)
			var probes := [p + Vector3(side, -3, 1), p + Vector3(side, -3, -2) if side != 0.0 else p + Vector3(0, -3, 1), p + Vector3(-side * 2.0, -3, 1)]
			if plan.volumes.any(func(other: AABB) -> bool: return probes.any(func(probe: Vector3) -> bool: return other.has_point(probe))): continue
			result.append({"at": p, "side": side if side != 0.0 else signf(p.x + 0.01), "tall": volume.size.y,
				"score": p.y * 0.5 + p.z * 0.6 + minf(volume.size.x * volume.size.z, 400.0) * 0.02 + rng.randf() * 12.0 - (6.0 if side == 0.0 else 0.0)})
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.score > b.score)
	return result

## Shrinks a bite until it clears everything that has to stay, or gives it up.
func _bite(at: Vector3, size: Vector3, heavy: bool, to_ground := false) -> bool:
	size *= Vector3(rng.randf_range(0.88, 1.12), rng.randf_range(0.88, 1.12), rng.randf_range(0.88, 1.12))
	for attempt in 5:
		var bite: Array[Dictionary] = [{"at": at, "size": size}]
		if at.y - size.y * (1.0 + ROUGH) > LOWEST and _guarded.all(func(box: AABB) -> bool: return reach(bite, box) > 1.0 + ROUGH):
			_bites.append(bite[0])
			_drop(bite[0], heavy, to_ground)
			return true
		size *= 0.88
	return false

# --- Where the debris lies ---------------------------------------------------

func _drop(bite: Dictionary, heavy: bool, to_ground: bool) -> void:
	var at: Vector3 = bite.at
	# What falls on a lower roof stays there.
	for volume: AABB in plan.volumes:
		if volume.end.y > at.y - bite.size.y * 0.9: continue
		var room := minf(volume.size.x, volume.size.z) * 0.5 - 1.0
		var spot := Vector3(at.x, volume.end.y, at.z).clamp(volume.position + Vector3(room, 0, room), volume.end - Vector3(room, 0, room))
		if room < 3.0 or Vector2(spot.x - at.x, spot.z - at.z).length() > bite.size.x + 2.0: continue
		plan.ruin.scree.append({"at": spot + Vector3(0, 0.3, 0), "radius": minf(room, 5.5)})
		break
	if not to_ground: return
	var wide := rng.randf_range(6.0, 7.4) if heavy else rng.randf_range(4.2, 5.0)
	while wide > 2.6:
		var best := Vector2.INF
		var home := Vector2(at.x, at.z)
		for ring in 30:
			if best != Vector2.INF: break # Rings widen, so the first spot is the nearest.
			for turn in 24:
				var spot := home + Vector2.from_angle(TAU * turn / 24.0) * ring * 1.2
				if spot.distance_to(home) < best.distance_to(home) and _lies(spot, wide): best = spot
		if best != Vector2.INF:
			_heap(best, wide, 4 if heavy else 2)
			return
		wide -= 0.7

## A heap leans on a wall or lies under an overhang, off the way in and inside the lot.
func _lies(at: Vector2, wide: float) -> bool:
	var wall := INF
	for rect: Rect2 in plan.footprint: wall = minf(wall, RelayGrounds._outside(rect, at))
	for body: Vector3 in plan.rounds: wall = minf(wall, at.distance_to(Vector2(body.x, body.y)) - body.z)
	var under: bool = plan.overhead.any(func(roof: Rect2) -> bool: return roof.has_point(at))
	if wall < 1.5 or wall > (16.0 if under else wide * 0.75 + 1.0): return false
	var reach_out := wide * 1.3 + 1.6
	var front := float(plan.depth) * 0.5
	var court := Vector2(plan.access_point.x, front + RelayGrounds.COURT + 4.0)
	return absf(at.x) + reach_out < 41.0 and at.y + reach_out < 41.0 and at.y - reach_out > -33.0 \
		and at.distance_to(court) - reach_out > RelayGrounds.COURT + 2.5 and absf(at.x - plan.access_point.x) - reach_out > 7.5

## Stepped boxes about the upright axis, which the RV, people and navigation all read.
func _heap(at: Vector2, wide: float, tiers: int) -> void:
	var turn := rng.randf() * TAU
	var steps: Array[Dictionary] = []
	var foot := Rect2(at, Vector2.ZERO)
	for tier in tiers:
		var half := wide * (1.0 - tier * 0.25)
		var size := Vector3(half * rng.randf_range(1.6, 1.8), TIER * (tier + 1), half * rng.randf_range(1.25, 1.6))
		var slide := Vector2.from_angle(rng.randf() * TAU) * wide * 0.07 * tier
		var pose := Transform3D(Basis(Vector3.UP, turn + rng.randf_range(-0.35, 0.35)), Vector3(at.x + slide.x, size.y * 0.5, at.y + slide.y))
		steps.append({"transform": pose, "size": size})
		plan.turned_boxes.append({"transform": pose, "size": size})
		var box := MegashelterPlan._turned_bounds(steps.back())
		foot = foot.merge(Rect2(box.position.x, box.position.z, box.size.x, box.size.z))
	plan.footprint.append(foot)
	plan.ruin.heaps.append({"at": Vector3(at.x, 0, at.y), "tiers": steps, "foot": foot})

static func drums(target: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for module: Dictionary in target.modules:
		if module.kind != "drum": continue
		result.append({"at": Vector2(module.transform.origin.x, module.transform.origin.z - module.size.z * 0.5), "radius": module.size.x * 0.5, "height": module.size.y - 2.4})
	return result
