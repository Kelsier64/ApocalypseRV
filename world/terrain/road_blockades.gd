class_name RoadBlockades
extends RefCounted
## Clusters of dead vehicles across a road. Most leave a winding gap one RV wide;
## the rest close the road, and then the ground beside it is proven drivable first.
## Everything here is plain 2D geometry in world XZ, computed on the planning worker.
const Kind := RoadWreck.Kind
const Lie := RoadWreck.Lie
## One draw per stretch keeps two blockades from ever crowding each other.
const SPAN := 300.0
const CHANCE := 0.8
## Draws for a closed road. Far fewer come true: most stretches lack level room for one or
## turn out to have no way around, which leaves about one blockade in five closed.
const CLOSED_ROLL := 0.7
const TRIES := 24
## Metres to either side of the middle that the driving line needs.
const GAP_REACH := 34.0
const CLOSED_REACH := 40.0
## Metres to either side of the middle that the vehicles of a gap take up.
const CLUSTER := 16.0
## No other road event stands this close to the middle of a blockade.
const QUIET := 48.0
## Keep off bridges, road ends, junctions, sites and steep or twisting stretches.
const END_CLEARANCE := 60.0
const CROSSING_CLEARANCE := 60.0
const SITE_CLEARANCE := 60.0
const STATION_CLEARANCE := 160.0
const JUNCTION_CLEARANCE := 22.0
const MAX_GRADE := 0.05
const MAX_GAP_GRADE := 0.08
const MAX_BEND := 0.35
const MAX_GAP_BEND := 0.5
## The production RV about its rear axle: half width with ladder and battery box, nose, tail, wheelbase, half track.
const HALF_WIDTH := 2.32
const NOSE := 9.51
const TAIL := 3.04
const WHEELBASE := 6.75
const TRACK := 1.67
## Air left on each side of the RV through a gap, and around the wrecks on the way past a closed road.
const MARGIN := 0.45
## A person fits through anything smaller than this; the RV does not.
const HOLE := 1.1
## Wheels and belly on the way around, well inside what first gear climbs on grass.
const MAX_PITCH := 0.10
const MAX_ROLL := 0.17
const MAX_HUMP := 0.30
const MAX_SOFTNESS := 0.5
const LOOT: Array[String] = ["res://props/gas_can.tscn", "res://props/scavenge_loot/seat_cushion.tscn", "res://props/scavenge_loot/cracked_headlight.tscn",
	"res://props/scavenge_loot/corroded_car_battery.tscn", "res://props/scavenge_loot/bald_tire.tscn", "res://props/scavenge_loot/alternator.tscn",
	"res://props/repair/tire_patch_kit.tscn", "res://props/lighting/road_flare.tscn"]
const PAINT: Array[Color] = [Color.WHITE, Color("c9b27a"), Color("8fa3b5"), Color("a8685a"), Color("d8d4c6"), Color("6f7f6a")]

## The stretch's blockade, or nothing. Reads only roads and sites, so every tile agrees on it.
static func slot(world: WorldField, road: OpenRoad, span: int) -> Dictionary:
	if span < 0 or road.use == OpenRoad.Use.TRAIL or not world.profile.road_blockades(): return {}
	var id := "road:%d:%s:%d" % [world.world_seed, road.id, span]
	var rng := SitePlan.random_for(world.world_seed, id, "blockade", 1)
	if rng.randf() >= CHANCE: return {}
	var closed := rng.randf() < CLOSED_ROLL
	var spots: Array[float] = []
	for attempt in TRIES: spots.append(span * SPAN + rng.randf_range(QUIET, SPAN - QUIET))
	for s in spots:
		if _allowed(world, road, s, closed): return {"id": id + ":blockade", "s": s, "closed": closed}
	return {}

static func _allowed(world: WorldField, road: OpenRoad, s: float, closed: bool) -> bool:
	var reach := CLOSED_REACH if closed else GAP_REACH
	if s < END_CLEARANCE or s > road.along[-1] - END_CLEARANCE or not road.clear_of_crossings(s, CROSSING_CLEARANCE): return false
	var middle := road.pose_at(s)
	var home := world.tiles.rect(world.tiles.at(middle.origin, world.profile), world.profile)
	for side: float in [-1.0, 1.0]:
		var end := road.pose_at(s + side * reach)
		# One tile plans and builds the whole cluster, and knows the ground of the way around it.
		if not home.grow(-8.0).has_point(_flat(road.pose_at(s + side * (reach if closed else CLUSTER)).origin)): return false
		if absf(end.origin.y - middle.origin.y) > (MAX_GRADE if closed else MAX_GAP_GRADE) * reach: return false
		if middle.basis.z.angle_to(end.basis.z) > (MAX_BEND if closed else MAX_GAP_BEND): return false
	for i in range(-5, 6):
		var p := _flat(road.pose_at(s + reach * i / 5.0).origin)
		if p.length() < RoadSpawns.SAFE_DISTANCE: return false
		var near := world.locations.nearest(p)
		if near.get("id") != road.id or near.other_distance < JUNCTION_CLEARANCE: return false
	for site in world.sites_near(middle.origin, STATION_CLEARANCE):
		var plan: SitePlan = site.get("plan")
		if plan == null: return false # The opening shelter.
		var margin := STATION_CLEARANCE if plan.role == PoiDefinition.Role.ANCHOR else SITE_CLEARANCE
		if plan.distance_to(_flat(middle.origin)) < margin + reach * 0.5: return false
	return true

static func _flat(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)

## Fills in the vehicles of a slot this tile owns. `cover` lists (x, z, radius) of everything
## solid beside the road.
static func compose(world: WorldField, road: OpenRoad, place: Dictionary, grid: TerrainGrid, cover: Callable) -> Dictionary:
	var rng := SitePlan.random_for(world.world_seed, place.id, "layout", 1)
	var middle := _at(road, place.s, 0.0)
	var solid: Array[Vector3] = cover.call(middle, CLOSED_REACH + NOSE)
	# No vehicle stands in a pole or a tree.
	var pegs: Array[PackedVector2Array] = []
	for item in solid:
		var at := Vector2(item.x, item.y)
		if at.distance_to(middle) < CLUSTER + 8.0: pegs.append(_box(at, Vector2.UP, Vector2.ONE * (item.z * 2.0 + 0.2)))
	var closed := {}
	if place.closed: closed = _close(world, road, place, grid, rng, solid, pegs)
	var result := closed if not closed.is_empty() else _gap(road, place, rng, pegs)
	if result.is_empty(): return {}
	result.id = place.id
	result.road = road.id
	result.s = place.s
	result.closed = not closed.is_empty()
	_dress(result, SitePlan.random_for(world.world_seed, place.id, "looks", 1), grid)
	return result

## World point `v` metres to the right of the road at station s.
static func _at(road: OpenRoad, s: float, v: float) -> Vector2:
	return _flat(road.pose_at(s) * Vector3(v, 0, 0))

## Rear-axle line through the given lateral offsets, one point per metre.
static func _line(road: OpenRoad, s: float, reach: float, offset: Callable) -> PackedVector2Array:
	var line := PackedVector2Array()
	for i in range(-int(reach), int(reach) + 1): line.append(_at(road, s + i, offset.call(float(i))))
	return line

## The ground the RV covers along a line, driven in either direction.
static func sweep(line: PackedVector2Array, margin: float, step := 2) -> Array[PackedVector2Array]:
	var result: Array[PackedVector2Array] = []
	for i in range(1, line.size() - 1, step):
		var ahead := line[i - 1].direction_to(line[i + 1])
		for way: Vector2 in [ahead, -ahead]:
			var side := way.orthogonal() * (HALF_WIDTH + margin)
			var nose := line[i] + way * (NOSE + margin)
			var tail := line[i] - way * (TAIL + margin)
			result.append(PackedVector2Array([nose - side, nose + side, tail + side, tail - side]))
	return result

static func _box(at: Vector2, heading: Vector2, size: Vector2) -> PackedVector2Array:
	var side := heading.orthogonal() * size.x * 0.5
	var nose := heading * size.y * 0.5
	return PackedVector2Array([at + nose - side, at + nose + side, at - nose + side, at - nose - side])

static func _hits(box: PackedVector2Array, others: Array[PackedVector2Array]) -> bool:
	var middle := (box[0] + box[2]) * 0.5
	var reach := box[0].distance_to(middle)
	for other in others:
		var centre := (other[0] + other[2]) * 0.5
		if middle.distance_to(centre) < reach + other[0].distance_to(centre) and RoadSpawns._footprints_overlap(box, other): return true
	return false

static func _vehicle(rng: RandomNumberGenerator) -> Dictionary:
	var kind := Kind.TRACTOR if rng.randf() < 0.14 else Kind.CAR
	var roll := rng.randf()
	var lie := Lie.WHEELS if roll < 0.70 or kind == Kind.TRACTOR else (Lie.ROOF if roll < 0.85 else Lie.SIDE)
	return {"kind": kind, "lie": lie}

## Width of a turned vehicle across the road.
static func _across(size: Vector2, turn: float) -> float:
	return absf(cos(turn)) * size.x + absf(sin(turn)) * size.y

static func _put(road: OpenRoad, s: float, v: float, turn: float, vehicle: Dictionary) -> Dictionary:
	var ahead := -road.pose_at(s).basis.z
	var heading := Vector2(ahead.x, ahead.z).rotated(turn)
	var at := _at(road, s, v)
	return {"kind": vehicle.kind, "lie": vehicle.lie, "at": at, "heading": heading,
		"footprint": _box(at, heading, RoadWreck.outline(vehicle.kind, vehicle.lie))}

## Two or three gates of wrecks around a gentle S that the RV can drive.
static func _gap(road: OpenRoad, place: Dictionary, rng: RandomNumberGenerator, pegs: Array[PackedVector2Array]) -> Dictionary:
	var s: float = place.s
	var half: float = OpenRoad.WIDTH[road.kind] * 0.5
	var edge := half + OpenRoad.SHOULDER
	# The line swings as far as the road allows and always crosses it between gates.
	var swing := minf(edge - HALF_WIDTH - MARGIN - 0.6, 1.9) * rng.randf_range(0.75, 1.0) * (1.0 if rng.randf() < 0.5 else -1.0)
	var pitch := rng.randf_range(19.0, 22.0)
	var line := _line(road, s, GAP_REACH, func(u: float) -> float:
		return swing * sin(PI * u / pitch) * (1.0 - smoothstep(pitch * 0.75, pitch * 1.5, absf(u))))
	var corridor := sweep(line, MARGIN, 1)
	var gates: Array[float] = [-pitch * 0.5, pitch * 0.5]
	if rng.randf() < 0.4: gates.append(0.0)
	var wrecks: Array[Dictionary] = []
	var taken: Array[PackedVector2Array] = corridor + pegs
	for gate in gates:
		for side: float in [-1.0, 1.0]:
			# Middle gates only narrow one side, or the cluster turns into a wall.
			if is_zero_approx(gate) and side != signf(swing): continue
			_fill(road, s + gate, side, edge, rng, taken, wrecks)
	if wrecks.size() < 2: return {}
	return {"wrecks": wrecks, "line": line}

## Fills one side of a gate from the driving corridor outward.
static func _fill(road: OpenRoad, s: float, side: float, edge: float, rng: RandomNumberGenerator, taken: Array[PackedVector2Array], wrecks: Array[Dictionary]) -> void:
	var inner := 0.0
	for count in 3:
		var vehicle := _vehicle(rng)
		var turn := rng.randf_range(-PI, PI)
		var shift := rng.randf_range(-1.2, 1.2)
		var gap := rng.randf_range(0.0, 0.3)
		var size := RoadWreck.outline(vehicle.kind, vehicle.lie)
		# A crosswise car needs room; otherwise it stands along the road with two wheels off it.
		for option: float in [turn, 0.25 * signf(turn), 0.0]:
			var found := {}
			var v := inner
			while v < edge + 1.3:
				var entry := _put(road, s + shift, side * v, option, vehicle)
				if not _hits(entry.footprint, taken):
					found = entry
					var looser := _put(road, s + shift, side * minf(v + gap, edge + 1.3), option, vehicle)
					if not _hits(looser.footprint, taken): found = looser
					break
				v += 0.15
			if found.is_empty(): continue
			wrecks.append(found)
			taken.append(found.footprint)
			inner = v + _across(size, option) * 0.5
			break
		if inner <= 0.0 or edge - inner < HOLE: return

## A wall from verge to verge, plus the driving line that gets past it.
static func _close(world: WorldField, road: OpenRoad, place: Dictionary, grid: TerrainGrid, rng: RandomNumberGenerator, solid: Array[Vector3], pegs: Array[PackedVector2Array]) -> Dictionary:
	var s: float = place.s
	var edge: float = OpenRoad.WIDTH[road.kind] * 0.5 + OpenRoad.SHOULDER
	var wrecks: Array[Dictionary] = []
	var taken := pegs.duplicate()
	var v := -edge - rng.randf_range(0.0, 0.5)
	while v < edge - 0.2:
		var vehicle := _vehicle(rng)
		var size := RoadWreck.outline(vehicle.kind, vehicle.lie)
		var turn := rng.randf_range(0.0, PI)
		# The last one closes the rest without sprawling over the verge.
		if edge - v < _across(size, turn) - 0.8: turn = rng.randf_range(-0.2, 0.2) if edge - v < 3.2 else rng.randf_range(0.5, 0.8)
		var width := _across(size, turn)
		var at := v + width * 0.5
		var entry := _put(road, s + rng.randf_range(-1.6, 1.6), at, turn, vehicle)
		if _hits(entry.footprint, taken): entry = _put(road, s, at, turn, vehicle)
		if _hits(entry.footprint, taken):
			v += 0.1
			continue
		wrecks.append(entry)
		taken.append(entry.footprint)
		v += width + rng.randf_range(0.05, HOLE - 0.35)
	var first := 1.0 if rng.randf() < 0.5 else -1.0
	for side: float in [first, -first]:
		for step in 7:
			var line := _around(road, s, side * (edge + HALF_WIDTH + 0.8 + step * 0.7))
			var lane := sweep(line, MARGIN, 3)
			if wrecks.any(func(entry: Dictionary) -> bool: return _hits(entry.footprint, lane)): continue
			if passable(world, grid, line, solid): return {"wrecks": wrecks, "line": line}
	return {}

## Leaves the road, passes the wall at `offset` and comes back, within the RV's steering.
static func _around(road: OpenRoad, s: float, offset: float) -> PackedVector2Array:
	var hold := 6.0
	return _line(road, s, CLOSED_REACH, func(u: float) -> float:
		return offset * (0.5 + 0.5 * cos(PI * clampf((absf(u) - hold) / (CLOSED_REACH - 6.0 - hold), 0.0, 1.0))))

## Whether the RV can follow the line on the built ground: grade, side slope, belly, mud, water,
## reserved ground, crossings and everything solid, both ways.
static func passable(world: WorldField, grid: TerrainGrid, line: PackedVector2Array, solid: Array[Vector3]) -> bool:
	for i in range(1, line.size() - 1, 2):
		var ahead := line[i - 1].direction_to(line[i + 1])
		for way: Vector2 in [ahead, -ahead]:
			var side := way.orthogonal()
			for item: Vector3 in solid:
				var to := Vector2(item.x, item.y) - line[i]
				var along := to.dot(way)
				var out := maxf(absf(to.dot(side)) - HALF_WIDTH, 0.0)
				var past := maxf(maxf(along - NOSE, -along - TAIL), 0.0)
				if Vector2(out, past).length() < item.z + 0.3: return false
			var front := line[i] + way * WHEELBASE
			var heights := PackedFloat32Array()
			for p: Vector2 in [line[i] - side * TRACK, line[i] + side * TRACK, front - side * TRACK, front + side * TRACK,
					line[i] + way * NOSE - side * TRACK, line[i] + way * NOSE + side * TRACK, line[i] - way * TAIL,
					line[i] + way * WHEELBASE * 0.5 - side, line[i] + way * WHEELBASE * 0.5 + side]:
				if not grid.probe(p.x, p.y) or grid.occupied or grid.wet: return false
				heights.append(grid.height)
			var rear := (heights[0] + heights[1]) * 0.5
			var nose := (heights[2] + heights[3]) * 0.5
			var rise := (nose - rear) / WHEELBASE
			if absf(rise) > MAX_PITCH: return false
			if maxf(absf(heights[0] - heights[1]), absf(heights[2] - heights[3])) > MAX_ROLL * TRACK * 2.0: return false
			if maxf(heights[4], heights[5]) > nose + rise * (NOSE - WHEELBASE) + MAX_HUMP or heights[6] > rear - rise * TAIL + MAX_HUMP: return false
			if maxf(heights[7], heights[8]) > (rear + nose) * 0.5 + MAX_HUMP: return false
		var road := world.locations.nearest(line[i])
		if road.get("crossing", OpenRoad.Crossing.NONE) != OpenRoad.Crossing.NONE: return false
		grid.probe(line[i].x, line[i].y)
		if world.softness(line[i], grid.height, road, OpenRoad.contact(road, grid.height)) > MAX_SOFTNESS: return false
	return true

## Looks, resting poses, spilled goods and a little loot.
static func _dress(plan: Dictionary, rng: RandomNumberGenerator, grid: TerrainGrid) -> void:
	var fire := rng.randf() < 0.35
	var lane := sweep(plan.line, 0.2)
	var spills: Array[Dictionary] = []
	var loot: Array[Dictionary] = []
	for index in plan.wrecks.size():
		var entry: Dictionary = plan.wrecks[index]
		entry.id = "%s:%d" % [plan.id, index]
		entry.scene = RoadWreck.SCENES[entry.kind]
		entry.burnt = rng.randf() < (0.6 if fire else 0.06)
		entry.tint = PAINT[rng.randi_range(0, PAINT.size() - 1)]
		entry.transform = rest(grid, entry.at, entry.heading, RoadWreck.outline(entry.kind, entry.lie))
		# Goods lie at the end of the vehicle that points away from the driving line.
		var spill := rng.randf()
		var way: Vector2 = entry.heading * (1.0 if rng.randf() < 0.5 else -1.0)
		var seed_value := rng.randi()
		var find := rng.randf()
		var prize := LOOT[rng.randi_range(0, LOOT.size() - 1)]
		var at: Vector2 = entry.at + way * (RoadWreck.outline(entry.kind, entry.lie).y * 0.5 + 1.0)
		var spot := _box(at, way, Vector2(1.8, 1.8))
		if _hits(spot, lane) or plan.wrecks.any(func(other: Dictionary) -> bool: return RoadSpawns._footprints_overlap(spot, other.footprint)): continue
		if not grid.probe(at.x, at.y): continue
		var pose := Transform3D(Basis(Vector3.UP, atan2(-way.x, -way.y)), Vector3(at.x, grid.height, at.y))
		if spill < 0.55: spills.append({"transform": pose, "seed": seed_value, "burnt": entry.burnt})
		if find < 0.3 and loot.size() < 2 and not entry.burnt:
			loot.append({"transform": pose.translated_local(Vector3(0.35, 0.45, 0.2)), "scene": prize, "id": entry.id + ":loot"})
	plan.spills = spills
	plan.loot = loot

## Lays a vehicle on the plane through the ground under its corners.
static func rest(grid: TerrainGrid, at: Vector2, heading: Vector2, size: Vector2) -> Transform3D:
	# Vector2.orthogonal points to the left of a heading seen from above.
	var side := -heading.orthogonal()
	var h := PackedFloat32Array()
	for offset: Vector2 in [heading * size.y * 0.32, -heading * size.y * 0.32, side * size.x * 0.4, -side * size.x * 0.4]:
		grid.probe(at.x + offset.x, at.y + offset.y)
		h.append(grid.height)
	var back := -Vector3(heading.x * size.y * 0.64, h[0] - h[1], heading.y * size.y * 0.64).normalized()
	var right := Vector3(side.x * size.x * 0.8, h[2] - h[3], side.y * size.x * 0.8).normalized()
	var up := back.cross(right).normalized()
	return Transform3D(Basis(up.cross(back).normalized(), up, back), Vector3(at.x, (h[0] + h[1] + h[2] + h[3]) * 0.25 + 0.03, at.y))

## Loose cargo, glass and soot. Appearance only: nothing here stops a wheel.
static func build_spill(chunk: Node3D, spill: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = spill.seed
	var pose: Transform3D = spill.transform
	var shape := PropMesh.new()
	var field: WorldField = chunk.get("field")
	if field != null:
		shape.ground = func(x: float, z: float) -> float:
			var point := pose * Vector3(x, 0, z)
			return field.height_at(point.x, point.z) - pose.origin.y
	var burnt: bool = spill.burnt
	for i in rng.randi_range(2, 4):
		var size := Vector3(rng.randf_range(0.4, 0.75), rng.randf_range(0.18, 0.4), rng.randf_range(0.3, 0.5))
		var tone: Color = VignetteKit.FADED[rng.randi_range(0, 3)].darkened(0.75 if burnt else 0.25)
		var at := shape.on_ground(rng.randf_range(-1.0, 1.0), rng.randf_range(-0.9, 0.9), size.y * 0.42)
		shape.box(size, Transform3D(Basis.from_euler(Vector3(rng.randf_range(-0.12, 0.12), rng.randf_range(0, TAU), rng.randf_range(-0.12, 0.12))), at), tone)
	if rng.randf() < 0.5:
		var foot := shape.on_ground(rng.randf_range(-1.0, 1.0), rng.randf_range(-0.9, 0.9), 0.02)
		shape.limb(foot, foot + Vector3(0.02, 0.2, 0.0), 0.34, 0.34, VignetteKit.RUBBER, 11, VignetteKit.RUST_DARK)
	shape.rubble(Vector3.ZERO, 1.3, 9, VignetteKit.BLACK if burnt else Color("77817d"), rng, 0.2)
	var node := shape.instance(chunk, "RoadWreckSpill%d" % chunk.get_child_count(), pose) as MeshInstance3D
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.visibility_range_end = 120.0
