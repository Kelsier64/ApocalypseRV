extends RefCounted
class_name RelayRemains
## What is left of a relay station's wartime perimeter: a few runs of chain-link
## with breaches, fallen posts and steel hedgehogs. The layout belongs to the
## station and never closes a ring; tiles build the pieces rooted on them. A
## standing span stops people and gives way to the RV like other light props.
const VERSION := 2
const SHARE := 0.8 ## Stations that kept one line of fence, apart from the walks RelayMix deals two.
const SIDE_SHARE := 0.8
const APART := 22.0 ## Between the two lines.
const RUN_UP := 12.0 ## From the road's end to the nearest line, for the same reason.
const CLIMB := 0.35 ## Most the last metres before a line may go up: the RV has to reach it with some speed.
const MAX_HEDGEHOGS := 3
const SPAN := PerimeterMeshes.SPAN
const REACH := 5 ## Most spans on either side of the way in.
const BREACH := 2 ## Fewest neighbouring spans that are down where people get through.
const BREACH_CLEAR := 1.8
const FLANK := 47.0 ## Side runs, inside the lot and beyond any rubble.
const LAYER := 1 << 3 ## Only the player's body scans it: monsters step over and see through the netting.
const SPEED_RETAINED := 0.94
enum State { STANDING, DOWN, GONE }

## Pieces in the site's local ground plane: {"from", "to", "mesh"}.
var pieces: Array[Dictionary] = []
var breaches := PackedVector2Array()
var hedgehogs: Array[Dictionary] = []

func _init(grounds: RelayGrounds) -> void:
	var rng := grounds.site.rng("relay_remains", VERSION)
	var picked := grounds.site.perimeter
	var fences := int(rng.randf() < SHARE)
	if fences > 0: rng.randf() # RelayMix deals the second line now. The spent draw keeps a fence's layout.
	if grounds.mix.has(RelayMix.Kind.FENCE): fences = 2
	fences = picked.get("fences", fences)
	var damage := rng.randf_range(0.25, 0.6)
	var count := rng.randi_range(0, MAX_HEDGEHOGS)
	count = picked.get("hedgehogs", count)
	if fences > 0:
		_front(grounds, rng, damage, fences)
		for side: float in [-1.0, 1.0]:
			if rng.randf() < SIDE_SHARE:
				var start := Vector2(side * FLANK, rng.randf_range(-24.0, 14.0))
				_run(rng, start, Vector2(0, 1), rng.randi_range(4, 8), damage, Vector2(side, 0))
	_block(grounds, rng, count)

## Across the way in. A walk has room for the line anywhere between its two
## turning areas; a drive passes through the old gate opening.
func _front(grounds: RelayGrounds, rng: RandomNumberGenerator, damage: float, fences: int) -> void:
	var site := grounds.site
	if site.walk <= 0.0:
		var y := site.footprint.end.y + 3.5
		for side: float in [-1.0, 1.0]:
			_run(rng, Vector2(side * (RelayGrounds.DRIVE * 0.5 + 3.0), y), Vector2(side, 0), rng.randi_range(2, REACH), damage, Vector2(0, 1))
		return
	var court := grounds.local(site.door_court)
	var end := grounds.local(site.connection)
	var axis := court.direction_to(end)
	var near := RelayGrounds.COURT + 4.0
	var far := court.distance_to(end) - RUN_UP
	if far < near: return
	var profile := RelayEarth.walk_profile(site)
	var length := court.distance_to(end)
	var line := grounds.line
	var front := grounds.front
	var places := PackedFloat32Array()
	var side := -1.0 if rng.randf() < 0.5 else 1.0
	if not front.runs.is_empty(): places.append(front.cross)
	for i in fences:
		var across := axis.orthogonal().rotated(rng.randf_range(-0.16, 0.16))
		var left := rng.randi_range(3, REACH)
		var right := rng.randi_range(3, REACH)
		var breach := -1
		var along := -1.0
		if i == 0 and line.felled.size() == 2 and front.runs.is_empty():
			# The pole came down on this line and opened it.
			var middle := line.felled[0].lerp(line.felled[1], 0.5) - court
			along = middle.dot(axis)
			if along < near or along > far: along = -1.0
			else:
				var off := (middle - axis * along).dot(across) / SPAN
				side = signf(off)
				if side < 0.0: left = REACH
				else: right = REACH
				breach = clampi(roundi(left + off - BREACH * 0.5), 0, left + right - BREACH)
		if breach < 0:
			# To the side the last breach was not on, so nobody walks straight through both.
			var half := (left + right) / 2
			# The long trench passes under one side, so the breach is on the other.
			if not front.runs.is_empty(): side = 1.0 if across.dot(axis.orthogonal()) * front.side > 0.0 else -1.0
			breach = rng.randi_range(0, half - BREACH) if side > 0.0 else rng.randi_range(half, left + right - BREACH)
			# Poles stand on that side, so the way through stays short of them.
			if not front.runs.is_empty() and not line.poles.is_empty(): breach = clampi(breach, left - BREACH, left)
			side = -side
			along = _place(rng, near, far, places, func(s: float) -> bool:
				if RelayLine.climb(profile, length, s) > CLIMB: return false
				for j in left + right + 1:
					var post := court + axis * s + across * (j - left) * SPAN
					if line.clearance(post) < 2.0 or line.clearance(post + across * SPAN * 0.5) < 2.0: return false
				return true)
			if along < 0.0: continue
		places.append(along)
		_run(rng, court + axis * along - across * left * SPAN, across, left + right, damage, axis, breach, front)

## A place along the way in that suits a line, or -1.
func _place(rng: RandomNumberGenerator, near: float, far: float, taken: PackedFloat32Array, suits: Callable) -> float:
	for attempt in 24:
		var at := rng.randf_range(near, far)
		if Array(taken).all(func(other: float) -> bool: return absf(other - at) >= APART) and suits.call(at): return at
	return -1.0

func _run(rng: RandomNumberGenerator, start: Vector2, along: Vector2, count: int, damage: float, out: Vector2, breach := -1, front: RelayFront = null) -> void:
	# The cranked arms lean out over whoever wants in. A mesh cannot be mirrored
	# in place, so walk the run from its other end instead.
	if Vector2(along.y, -along.x).dot(out) < 0.0:
		start += along * count * SPAN
		along = -along
		if breach >= 0: breach = count - BREACH - breach
	var states: Array[State] = []
	var state := State.STANDING
	for i in count:
		# Damage comes in stretches rather than one span at a time.
		if i == 0 or rng.randf() < 0.55:
			state = State.STANDING if rng.randf() > damage else State.DOWN if rng.randf() < 0.6 else State.GONE
		var open := breach >= 0 and i >= breach and i < breach + BREACH
		states.append(State.DOWN if open and state == State.STANDING else state)
	if breach >= 0:
		# Something must stand for a person to follow along to the breach.
		var beside: Array = range(breach) if breach >= count - breach - BREACH else range(breach + BREACH, count)
		if beside.size() > 2: beside = beside.slice(-2) if beside[0] == 0 else beside.slice(0, 2)
		for i: int in beside: states[i] = State.STANDING
		for i in BREACH: breaches.append(start + along * (breach + i + 0.5) * SPAN)
	if front != null and not front.runs.is_empty():
		for i in count:
			if front.distance(start + along * (i + 0.5) * SPAN) < RelayFront.LIP + SPAN * 0.5: states[i] = State.GONE
	for i in count + 1:
		var a := start + along * i * SPAN
		var b := a + along * SPAN
		var roll := rng.randf()
		if front != null and front.distance(a) < RelayFront.LIP: continue
		if i < count and states[i] == State.STANDING:
			_add(&"chainlink_0" if roll < 0.42 else &"chainlink_1" if roll < 0.76 else &"chainlink_2", a, b)
		elif i > 0 and states[i - 1] == State.STANDING: _add(&"chainlink_3", a, b)
		elif i < count and states[i] == State.DOWN: _add(&"chainlink_down_0", a, b)
		elif roll < 0.35: _add(&"chainlink_down_1", a, b)
		elif roll < 0.6: _add(&"chainlink_down_2", a, b)

func _add(mesh: StringName, from: Vector2, to: Vector2) -> void:
	pieces.append({"mesh": mesh, "from": from, "to": to})

## Beside the way in, never on the straight foot passage or a turning area.
func _block(grounds: RelayGrounds, rng: RandomNumberGenerator, count: int) -> void:
	var site := grounds.site
	var from := grounds.court
	var to := grounds.local(site.connection)
	for i in count:
		for attempt in 12:
			var at := from.lerp(to, rng.randf_range(0.1, 1.0)) + Vector2(rng.randf_range(-15.0, 15.0), rng.randf_range(-2.0, 2.0))
			if grounds.gap(at) < 2.5 or site.walk_distance(grounds.world(at)) < 2.5: continue
			if clearance(at) < 3.5 or grounds.line.clearance(at) < 3.5 or grounds.front.distance(at) < RelayFront.LIP + 1.2 or hedgehogs.any(func(other: Dictionary) -> bool: return at.distance_to(other.at) < 5.0): continue
			hedgehogs.append({"at": at, "yaw": rng.randf_range(-PI, PI), "tilt": rng.randf_range(-0.14, 0.14)})
			break

## Metres from the nearest fence piece or breach.
func clearance(at: Vector2) -> float:
	var best := INF
	for piece in pieces: best = minf(best, at.distance_to(Geometry2D.get_closest_point_to_segment(at, piece.from, piece.to)))
	for breach in breaches: best = minf(best, at.distance_to(breach))
	return best

func blocks_breach(at: Vector2, radius: float) -> bool:
	for breach in breaches:
		if at.distance_to(breach) < BREACH_CLEAR + radius: return true
	return false

## Worker half: the pieces rooted on one tile, resting on its sampled ground.
## `claims` are (x, z, radius) circles that scatter must leave free.
static func plan_tile(field: WorldField, key: Vector2i, grid: TerrainGrid) -> Dictionary:
	var standing: Array[Dictionary] = []
	var result := {"standing": standing, "fallen": {}, "hedgehogs": [], "claims": [], "line": {}, "front": {}, "wrecks": [], "loot": [], "abandoned": false}
	var bounds := field.tiles.rect(key, field.profile)
	var region := field.regions.plan(field.regions.at(bounds.get_center()))
	if not region.relay or not bounds.grow(RelayGrounds.REACH + 40.0).has_point(region.station): return result
	var grounds := field.grounds(field.locations.relay(region))
	var remains := grounds.remains
	result.line = RelayLine.plan_tile(field, key, grid, grounds, result.claims)
	result.front = RelayFront.plan_tile(field, key, grid, grounds, result.claims)
	result.merge(RelayWrecks.plan_tile(field, key, grid, grounds, result.claims), true)
	result.abandoned = field.relay_abandoned(grounds.site.id)
	for breach in remains.breaches:
		var p := grounds.world(breach)
		result.claims.append(Vector3(p.x, p.y, BREACH_CLEAR))
	for piece in remains.pieces:
		var a := grounds.world(piece.from)
		var b := grounds.world(piece.to)
		if not bounds.has_point(a) or grounds.gap(piece.from) < 0.5: continue
		# Other roads and water broke through long ago.
		if not grid.probe(a.x, a.y) or grid.wet or grid.edge < 2.5: continue
		var start := Vector3(a.x, grid.height, a.y)
		var end := Vector3(b.x, grid.height if grid.probe(b.x, b.y) else field.height_at(b.x, b.y), b.y)
		var span := end - start
		var forward := span.normalized()
		var right := Vector3.UP.cross(forward).normalized()
		var pose := Transform3D(Basis(right, forward.cross(right), forward), start)
		pose = pose.scaled_local(Vector3(1, 1, span.length() / SPAN))
		var id: StringName = piece.mesh
		if id == &"chainlink_2" and ScatterScenery.bare_soil(field, a): id = &"chainlink_0"
		if ScatterMeshes.POSTS.has(id): standing.append({"mesh": id, "pose": pose})
		else:
			if not result.fallen.has(id): result.fallen[id] = []
			result.fallen[id].append(pose)
		for t: float in [0.0, 0.5]:
			var p := a.lerp(b, t)
			result.claims.append(Vector3(p.x, p.y, 0.7))
	var trees := field.trees(key, grid)
	for item in remains.hedgehogs:
		var p := grounds.world(item.at)
		if not bounds.grow(-ScatterScenery.SEAM - PerimeterMeshes.BEAM).has_point(p) or not grid.probe(p.x, p.y) or grid.wet or grid.edge < 4.0: continue
		if trees.any(func(tree: Dictionary) -> bool: return p.distance_to(Vector2(tree.point.x, tree.point.z)) < 1.6): continue
		var basis := Basis(Vector3.UP, item.yaw) * Basis(Vector3.RIGHT, item.tilt)
		result.hedgehogs.append(Transform3D(basis, Vector3(p.x, grid.height - 0.08, p.y)))
		result.claims.append(Vector3(p.x, p.y, 1.2))
	return result

static func build(chunk: ChunkGenerator, planned: Dictionary) -> void:
	if not planned.line.is_empty(): RelayLine.build(chunk, planned.line, planned.abandoned)
	BreakableProps.build(chunk, "RelayFence", planned.standing, LAYER | TreeImpact.SHRUB_LAYER, SPEED_RETAINED)
	for id: StringName in planned.fallen:
		for entry: Dictionary in ForestScenery.batch(chunk, "RelayFence_%s" % id, ScatterMeshes.mesh(id), planned.fallen[id]).values():
			entry.node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if planned.hedgehogs.is_empty(): return
	ForestScenery.batch(chunk, "Hedgehogs", ScatterMeshes.mesh(&"hedgehog_0"), planned.hedgehogs)
	var body := StaticBody3D.new()
	body.name = "HedgehogSolids"
	var box := BoxShape3D.new()
	box.size = Vector3(0.17, 0.18, PerimeterMeshes.BEAM)
	for pose: Transform3D in planned.hedgehogs:
		for beam in PerimeterMeshes.beams():
			var shape := CollisionShape3D.new()
			shape.shape = box
			shape.transform = pose * beam
			# Steel this heavy holds a winch line like a boulder does.
			shape.add_to_group(RecoveryWinch.ANCHORS)
			body.add_child(shape)
	chunk.add_child(body)
