extends RefCounted
class_name RelayLine
## The power line that followed a relay station's road before the road broke off:
## leaning poles beside the walk, one of them down, and the live side's wire on
## the ground where it parted. The building feeds the line, so the wire sparks
## while its station has power: at once at one on the air, after the repair at a
## dead one. Coordinates are the site's, like those of RelayGrounds.
const VERSION := 1
const SPACING := Vector2(23.0, 29.0)
const SIDE := Vector2(7.5, 9.5) ## Metres from the middle of the way in, clear of the RV's lane.
const FIRST := RelayGrounds.COURT + 4.0
const END := 3.0 ## Metres the last pole stands short of the road's end.
const TIP := Vector2(1.5, 2.5) ## Metres between the live end and the middle of the way in.
const BOARD := 8.5 ## Longest reach of the lying pole from its stump.
const CUTTING := 0.9 ## Metres trunks keep from the wires, and more from a pole, so it shows.
const POLE_CUTTING := 2.6
const REACH := 45.0 ## The building's wall is no farther than this from the first pole.
const FEED := 8.0 ## Height of the wires on that wall.

## Pole feet in order from the building, with the horizontal lean per metre of height.
var poles := PackedVector2Array()
var leans := PackedVector2Array()
var side := 1.0 ## The side of the way in the poles stand on, along the axis' orthogonal.
var parted := -1 ## The pole whose wire hangs down. The next one is felled.
var felled := PackedVector2Array() ## Stump and tip of the lying pole.
var live := PackedVector2Array() ## The live wire on the ground, from below its pole to the tip.
var feed := Vector2.INF ## Where the wires meet the wall.
var _wires: Array[PackedVector2Array] = []

func _init(grounds: RelayGrounds) -> void:
	var site := grounds.site
	if site.walk <= 0.0: return
	var rng := site.rng("relay_line", VERSION)
	rng.randf() # Dealing moved to RelayMix. The spent draw keeps a line's layout.
	if not grounds.mix.has(RelayMix.Kind.LINE): return
	var length := site.door_court.distance_to(site.connection)
	var spacing := rng.randf_range(SPACING.x, SPACING.y)
	var count := 1 + floori((length - END - FIRST) / spacing)
	if count < 2: return
	var from := grounds.local(site.door_court)
	var axis := from.direction_to(grounds.local(site.connection))
	side = -1.0 if rng.randf() < 0.5 else 1.0
	var out := axis.orthogonal() * side
	for i in count:
		poles.append(from + axis * (FIRST + i * spacing + rng.randf_range(-1.0, 1.0)) + out * rng.randf_range(SIDE.x, SIDE.y))
		leans.append(Vector2.from_angle(rng.randf_range(-PI, PI)) * rng.randf_range(0.02, 0.13))
	_part(rng, RelayEarth.walk_profile(site), from, axis, length)
	leans[parted] = axis * rng.randf_range(0.12, 0.2) - out * rng.randf_range(0.0, 0.06)
	var foot := poles[parted]
	var aside := (foot - from).dot(out)
	var tip := foot + axis * rng.randf_range(7.5, 10.0) - out * (aside - rng.randf_range(TIP.x, TIP.y))
	var down := foot + axis * rng.randf_range(2.6, 3.6) - out * rng.randf_range(0.6, 1.2)
	var bend := down.lerp(tip, 0.5) + axis * rng.randf_range(0.6, 1.4)
	for i in 9: live.append(down.bezier_interpolate(down.lerp(bend, 0.6), bend.lerp(tip, 0.4), tip, i / 8.0))
	for step in ceili(REACH * 2.0):
		var at := poles[0] - Vector2(0, step * 0.5)
		if grounds.wall(at) > 0.3 - RelayGrounds.FACADE: continue
		feed = at
		break
	if feed.is_finite(): _wires.append(PackedVector2Array([feed, poles[0]]))
	for i in count - 1:
		if i != parted: _wires.append(PackedVector2Array([poles[i], poles[i + 1]]))

## Picks the break. The pole beyond it falls along the way in, so fence can lie
## under it; the RV should not have to climb to that fence.
func _part(rng: RandomNumberGenerator, profile: PackedFloat32Array, from: Vector2, axis: Vector2, length: float) -> void:
	var offset := rng.randi()
	for level in [true, false]:
		for i in poles.size() - 1:
			parted = (i + offset) % (poles.size() - 1)
			var along := (poles[parted + 1] - from).dot(axis)
			var onward := 1.0 if along + BOARD < length - END else -1.0
			if level and climb(profile, length, along + onward * BOARD * 0.5) > RelayRemains.CLIMB: continue
			var lie := (axis * onward).rotated(rng.randf_range(-0.22, 0.22))
			felled = PackedVector2Array([poles[parted + 1], poles[parted + 1] + lie * BOARD])
			return

## Metres the last stretch towards a point on the way in goes up, coming from the road.
static func climb(profile: PackedFloat32Array, length: float, along: float) -> float:
	return RelayEarth.read(profile, along / length) - RelayEarth.read(profile, (along + 8.0) / length)

## Metres from anything solid or live on the ground.
func clearance(at: Vector2) -> float:
	var best := INF
	for i in poles.size():
		if i != parted + 1: best = minf(best, at.distance_to(poles[i]))
	if felled.size() == 2: best = minf(best, _off(at, felled[0], felled[1]) - 0.3)
	for i in live.size() - 1: best = minf(best, _off(at, live[i], live[i + 1]))
	return best

## Trunks keep out of the line's cutting.
func blocks(at: Vector2, radius: float) -> bool:
	if poles.is_empty(): return false
	if clearance(at) < CUTTING + radius: return true
	for pole in poles:
		if at.distance_to(pole) < POLE_CUTTING + radius: return true
	for wire in _wires:
		if _off(at, wire[0], wire[1]) < CUTTING + radius: return true
	return false

static func _off(at: Vector2, a: Vector2, b: Vector2) -> float:
	return at.distance_to(Geometry2D.get_closest_point_to_segment(at, a, b))

## Worker half: what this tile owns, resting on the ground. Every tile decides
## alike which poles still stand, so wires meet across a border.
static func plan_tile(field: WorldField, key: Vector2i, grid: TerrainGrid, grounds: RelayGrounds, claims: Array) -> Dictionary:
	var line := grounds.line
	var result := {"poles": [], "wires": [], "felled": [], "live": {}}
	if line.poles.is_empty(): return result
	var bounds := field.tiles.rect(key, field.profile)
	var rise := func(at: Vector2, lift := 0.0) -> Vector3:
		var p := grounds.world(at)
		var level := grid.height if bounds.has_point(p) and grid.probe(p.x, p.y) else field.height_at(p.x, p.y)
		return Vector3(p.x, level + lift, p.y)
	var axis := grounds.site.door_court.direction_to(grounds.site.connection)
	var facing := Basis.looking_at(Vector3(axis.x, 0, axis.y))
	var stands: Array[bool] = []
	var tops: Array[Transform3D] = []
	for i in line.poles.size():
		var p := grounds.world(line.poles[i])
		var ground := field.surface(p.x, p.y)
		stands.append(not is_finite(ground.water_height) and ground.road.get("distance", INF) > 5.0 and grounds.gap(line.poles[i]) > 1.0)
		var lean := grounds.world(line.leans[i]) - grounds.world(Vector2.ZERO)
		var up := Vector3(lean.x, 1.0, lean.y).normalized()
		tops.append(Transform3D(Basis(Quaternion(Vector3.UP, up)) * facing, Vector3(p.x, ground.height - 0.25, p.y)))
	var fallen := line.parted + 1
	for i in line.poles.size():
		var p := grounds.world(line.poles[i])
		if not stands[i] or not bounds.has_point(p): continue
		claims.append(Vector3(p.x, p.y, 0.8))
		if i == fallen: continue
		result.poles.append(tops[i])
		if i == 0 and line.feed.is_finite():
			var wall: Vector3 = Vector3(grounds.world(line.feed).x, grounds.site.building.origin.y + FEED, grounds.world(line.feed).y)
			for x: float in LineMeshes.ARMS: result.wires.append([tops[0] * LineMeshes.arm(x), wall + facing * Vector3(x * 0.6, 0, 0), 1.1])
		if i + 1 < line.poles.size() and i != line.parted and i + 1 != fallen and stands[i + 1]:
			for x: float in LineMeshes.ARMS: result.wires.append([tops[i] * LineMeshes.arm(x), tops[i + 1] * LineMeshes.arm(x), 1.3])
	if stands[fallen]: line._fell(result, rise, bounds, grounds, claims, tops, stands)
	if stands[line.parted] and bounds.has_point(grounds.world(line.poles[line.parted])): line._hang(result, rise, claims, tops[line.parted], grounds)
	return result

func _fell(result: Dictionary, rise: Callable, bounds: Rect2, grounds: RelayGrounds, claims: Array, tops: Array[Transform3D], stands: Array[bool]) -> void:
	if not bounds.has_point(grounds.world(felled[0])): return
	var a: Vector3 = rise.call(felled[0], 0.32)
	var b: Vector3 = rise.call(felled[1], 0.3)
	# Rest on the highest ground in between.
	var lift := 0.0
	for i in range(1, 8):
		var ground: Vector3 = rise.call(felled[0].lerp(felled[1], i / 8.0), 0.1)
		lift = maxf(lift, ground.y - lerpf(a.y, b.y, i / 8.0))
		claims.append(Vector3(ground.x, ground.z, 0.6))
	a.y += lift
	b.y += lift
	claims.append(Vector3(b.x, b.z, 1.7))
	var lying := Transform3D(Basis.looking_at(b - a, Vector3.UP, true), a)
	result.felled.append({"pose": lying, "stump": rise.call(felled[0], -0.1)})
	var beyond := parted + 2
	if beyond < poles.size() and stands[beyond]:
		for x: float in LineMeshes.ARMS: result.wires.append([tops[beyond] * LineMeshes.arm(x), lying * LineMeshes.lying_arm(x), 0.5])

func _hang(result: Dictionary, rise: Callable, claims: Array, top: Transform3D, grounds: RelayGrounds) -> void:
	var path := PackedVector3Array()
	for i in live.size():
		# Follow the ground between the points as well.
		if i > 0: path.append(rise.call(live[i - 1].lerp(live[i], 0.5), 0.05))
		path.append(rise.call(live[i], 0.05))
	for point in path: claims.append(Vector3(point.x, point.z, 0.5))
	var near := func(a: float, b: float) -> bool:
		return (top * LineMeshes.arm(a)).distance_squared_to(path[0]) < (top * LineMeshes.arm(b)).distance_squared_to(path[0])
	var arms := LineMeshes.ARMS.duplicate()
	arms.sort_custom(near)
	var from: Vector3 = top * LineMeshes.arm(arms[0])
	# Slack wire drops from the arm and runs out along the ground.
	var drop := PackedVector3Array()
	for i in 9:
		var t := i / 8.0
		var at := from.lerp(path[0], t)
		at.y = lerpf(from.y, path[0].y, 1.0 - pow(1.0 - t, 2.2))
		drop.append(at)
	var spill := []
	for x: float in arms.slice(1):
		var start: Vector3 = top * LineMeshes.arm(x)
		var end := start.lerp(path[0], 0.2)
		end.y = path[0].y + 3.4 + absf(x) # Out of reach.
		spill.append([start, end])
	result.live = {"drop": drop, "path": path, "spill": spill, "id": grounds.site.id}

static func build(chunk: ChunkGenerator, planned: Dictionary, abandoned: bool) -> void:
	for pose: Transform3D in planned.poles:
		var pole := RoadsideKit.instantiate_module("pole")
		pole.transform = pose
		chunk.add_child(pole)
	var wires := PropMesh.new()
	for wire: Array in planned.wires: wires.wire(wire[0], wire[1], wire[2], 0.055, OpenRoadside.CABLE, 9)
	if not planned.live.is_empty():
		for points: PackedVector3Array in [planned.live.drop, planned.live.path]:
			for i in points.size() - 1: wires.beam(points[i], points[i + 1], 0.06, 0.06, OpenRoadside.CABLE.darkened(0.35))
		for loose: Array in planned.live.spill: wires.wire(loose[0], loose[1], 0.12, 0.05, OpenRoadside.CABLE, 4)
	if not wires.is_empty():
		var drawn := wires.instance(chunk, "RelayWires", Transform3D.IDENTITY) as MeshInstance3D
		drawn.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for item: Dictionary in planned.felled:
		LineMeshes.lying().instance(chunk, "FelledPole", item.pose)
		LineMeshes.stump().instance(chunk, "PoleStump", Transform3D(Basis.IDENTITY, item.stump))
	if planned.live.is_empty(): return
	var live_wire := LiveWire.SCENE.instantiate() as LiveWire
	live_wire.setup(planned.live, abandoned)
	chunk.add_child(live_wire)
