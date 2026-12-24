@tool
extends PoiRoom
## Poured-concrete stairs between two bunker floors. The scene authors the doors,
## route markers and lamps; the structure is generated from them. Doors use both
## sockets, so frames are part of the structure.

enum Layout {SWITCHBACK, WELL, STRAIGHT}
enum Surface {CONCRETE, PAINT, STEEL, FLOOR, WORN_STEEL}
## The room finish replaces the concrete, paint and floor materials by identity.
const MATERIALS: Array[Material] = [
	preload("res://world/poi_kit/materials/bunker/v2/concrete.tres"),
	preload("res://world/poi_kit/materials/bunker/v2/paint.tres"),
	preload("res://world/poi_kit/materials/bunker/v2/steel.tres"),
	preload("res://world/poi_kit/materials/bunker/v2/floor.tres"),
	preload("res://world/poi_kit/materials/bunker/v2/worn_steel.tres")]
const WALL := 0.24
const SLAB := 0.24
const LANDING := 2.11 ## Depth, leaving the full door clearance flat.
const TREAD_RISE := 0.165
const SPINE := 0.24
const PARAPET := 0.2 ## Wall along the open side of a well or straight flight.
const GOING := 0.3
const NOSING := 0.065 ## Wide enough to stay a solid line down a whole flight.
## The spine and landing edge stand this far above the walking line.
const CURB := 0.22
const RAIL := 0.95
## Collision above the curb. A standing jump peaks below it, so a rail never
## becomes a shortcut between floors.
const GUARD := 1.25
const WAINSCOT := 1.25
const SKIRTING := 0.15

@export var layout := Layout.SWITCHBACK

var _built := false
var _inner := Vector2.ZERO
var _visuals: Node3D
var _solids: StaticBody3D
var _batches: Array[MegashelterKit.Batch] = []


func _notification(what: int) -> void:
	if what == NOTIFICATION_SCENE_INSTANTIATED: _build()


func _build() -> void:
	if _built: return
	_built = true
	_inner = footprint * 0.5 - Vector2.ONE * WALL
	_visuals = get_node("Visuals")
	_solids = StaticBody3D.new()
	_solids.name = "Structure"
	get_node("Collision").add_child(_solids)
	for surface in MATERIALS.size(): _batches.append(MegashelterKit.Batch.new())
	_shell()
	match layout:
		Layout.SWITCHBACK: _switchback()
		Layout.WELL: _well()
		Layout.STRAIGHT: _straight()
	for surface in _batches.size():
		if _batches[surface].vertices.is_empty(): continue
		_add_mesh(str(Surface.keys()[surface]).to_pascal_case(), _batches[surface].mesh(), MATERIALS[surface])
	_batches.clear()


## Two flights share a turn landing. A solid spine between them hides one flight
## from the other and leaves a dark recess under the upper one.
func _switchback() -> void:
	var lower := socket_transform(get_socket(&"lower")).origin
	var upper := socket_transform(get_socket(&"upper")).origin
	var side := signf(upper.x)
	var middle := upper.y * 0.5
	var edge := _inner.y - LANDING
	var width := _inner.x - SPINE * 0.5
	var lane := side * (SPINE * 0.5 + width * 0.5)

	_landing(middle, Rect2(-_inner.x, -_inner.y, _inner.x * 2, LANDING))
	# The space under the turn is too low to stand in.
	_box(Vector3(0, (middle - SLAB) * 0.5, -(edge + _inner.y) * 0.5), Vector3(_inner.x * 2, middle - SLAB, LANDING), Surface.CONCRETE)
	_landing(upper.y, Rect2(-_inner.x, edge, _inner.x * 2, LANDING))
	_box(Vector3(0, upper.y - SLAB - 0.1, edge + 0.17), Vector3(_inner.x * 2, 0.2, 0.34), Surface.CONCRETE)
	_flight(Vector3(-lane, lower.y, edge), Vector3(-lane, middle, -edge), width)
	_flight(Vector3(lane, middle, -edge), Vector3(lane, upper.y, edge), width)

	# The curb past the top of the flight also closes the landing over the well.
	var corner := edge + SPINE * 0.25
	var end := corner + SPINE * 0.25
	_prism(Transform3D.IDENTITY, -SPINE * 0.5, SPINE * 0.5, [Vector2(-edge, 0), Vector2(-edge, middle + CURB),
		Vector2(edge, upper.y + CURB), Vector2(end, upper.y + CURB), Vector2(end, 0)])
	_box(Vector3(-side * (_inner.x + SPINE * 0.5) * 0.5, upper.y + CURB * 0.5, corner), Vector3(width, CURB, SPINE * 0.5), Surface.CONCRETE)
	var newel := Vector3(0, upper.y + CURB, corner)
	_guard(Vector3(0, middle + CURB, -edge + 0.05), newel)
	_guard(newel, Vector3(-side * (_inner.x - 0.08), upper.y + CURB, corner))

	# Paint follows the walking line on every wall it touches.
	var outer := side * _inner.x
	var face := SPINE * 0.5
	_paint(Vector3(-outer, 0, edge), Vector3(-outer, 0, _inner.y))
	_paint(Vector3(-outer, 0, edge), Vector3(-outer, middle, -edge))
	_paint(Vector3(outer, 0, -edge), Vector3(outer, 0, _inner.y))
	_paint(Vector3(outer, middle, -edge), Vector3(outer, upper.y, edge))
	for x: float in [-outer, outer]:
		_paint(Vector3(x, middle, -_inner.y), Vector3(x, middle, -edge))
		_paint(Vector3(x, upper.y, edge), Vector3(x, upper.y, _inner.y))
	_paint(Vector3(-_inner.x, middle, -_inner.y), Vector3(_inner.x, middle, -_inner.y))
	for y: float in [0.0, upper.y]: _paint(Vector3(-_inner.x, y, _inner.y), Vector3(_inner.x, y, _inner.y))
	_paint(Vector3(side * face, 0, -edge), Vector3(side * face, 0, edge), Vector3(side, 0, 0))
	_paint(Vector3(minf(side * face, outer), 0, -edge), Vector3(maxf(side * face, outer), 0, -edge), Vector3.BACK)

	for rail: Array in [[-lane - side * (width * 0.5 - 0.14), -side, lower.y, 1], [-lane + side * (width * 0.5 - 0.14), side, lower.y, 1], [lane + side * (width * 0.5 - 0.14), side, middle, -1]]:
		var low := Vector3(rail[0], rail[2] + 0.96, edge * rail[3])
		_pieces(StairPieces.wall_rail(low, low + Vector3(0, middle, -2.0 * edge * rail[3]), Vector3(rail[1] * 0.14, 0, 0)))
	_risers(Vector3(side * (_inner.x - 0.32), middle, -_inner.y + 0.14))


## Three equal flights climb the walls of a square room around an open well. The
## upper landing overlooks it, so both floors see each other.
func _well() -> void:
	var top := socket_transform(get_socket(&"upper")).origin.y
	var outer := _inner.x
	var rise := top / 3.0
	var hole := roundi(rise / TREAD_RISE) * GOING * 0.5
	var width := outer - hole
	var bases: Array[float] = [0.0, -rise, NAN]
	for i in 3:
		var pose := Transform3D(Basis(Vector3.UP, -PI * 0.5 * i), Vector3.UP * rise * i)
		_leg(pose, outer, hole, hole, rise, bases[i])
		if i == 2: break
		var turn := pose * Vector3(-outer, rise, -outer)
		_paint(pose * Vector3(-outer, rise, -hole), turn)
		_paint(turn, pose * Vector3(-hole, rise, -outer))
	_landing(rise, Rect2(-outer, -outer, width, width))
	_landing(rise * 2.0, Rect2(hole, -outer, width, width))
	_landing(top, Rect2(-outer, hole, outer * 2, _inner.y - hole))
	_balcony(top, hole - PARAPET * 0.5, hole - PARAPET * 0.5, -outer)
	# The first two flights are closed below. The recess starts past this wall.
	_end_wall(Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3.UP * rise), outer, hole, hole, rise, -rise)
	_paint(Vector3(-outer, 0, hole), Vector3(-outer, 0, _inner.y))
	_paint(Vector3(outer, 0, -outer), Vector3(outer, 0, _inner.y))
	_paint(Vector3(hole, 0, -outer), Vector3(outer, 0, -outer))
	for x: float in [-outer, outer]: _paint(Vector3(x, top, hole), Vector3(x, top, _inner.y))
	for y: float in [0.0, top]: _paint(Vector3(-outer, y, _inner.y), Vector3(outer, y, _inner.y))
	_risers(Vector3(-outer + 0.32, rise, -outer + 0.14))


## One long flight in line with both doors. The aisle beside it runs back to an
## alcove under the upper landing.
func _straight() -> void:
	var upper := socket_transform(get_socket(&"upper")).origin
	var edge := _inner.y - LANDING
	var side := -upper.x * 2.0 - _inner.x # The door is centred on the flight.
	_leg(Transform3D.IDENTITY, _inner.x, side, edge, upper.y, 0.0)
	_end_wall(Transform3D.IDENTITY, _inner.x, side, edge, upper.y, 0.0)
	_landing(upper.y, Rect2(-_inner.x, -_inner.y, _inner.x * 2, LANDING))
	_balcony(upper.y, -edge + PARAPET * 0.5, -side + PARAPET * 0.5, _inner.x)
	for x: float in [-_inner.x, _inner.x]: _paint(Vector3(x, upper.y, -_inner.y), Vector3(x, upper.y, -edge))
	for y: float in [0.0, upper.y]: _paint(Vector3(-_inner.x, y, -_inner.y), Vector3(_inner.x, y, -_inner.y))
	_paint(Vector3(-_inner.x, 0, -_inner.y), Vector3(-_inner.x, 0, -edge))
	_paint(Vector3(-_inner.x, 0, edge), Vector3(-_inner.x, 0, _inner.y))
	_paint(Vector3(_inner.x, 0, -_inner.y), Vector3(_inner.x, 0, _inner.y))
	_paint(Vector3(-_inner.x, 0, _inner.y), Vector3(_inner.x, 0, _inner.y))
	_risers(Vector3(_inner.x - 0.32, 0, -_inner.y + 0.14))


## A flight climbing toward local -Z between a wall at -outer and a parapet at
## -inner. The parapet stands on base, or hangs from the flight when base is NAN.
func _leg(pose: Transform3D, outer: float, inner: float, half: float, rise: float, base: float) -> void:
	var lane := -(outer + inner) * 0.5
	_flight(Vector3(lane, 0, half), Vector3(lane, rise, -half), outer - inner, pose)
	var hung := is_nan(base)
	var foot := -0.36 if hung else base
	_prism(pose, -inner, -inner + PARAPET, [Vector2(-half, rise + foot if hung else base), Vector2(-half, rise + CURB), Vector2(half, CURB), Vector2(half, foot)])
	var rail := -inner + PARAPET * 0.5
	var inset := half - PARAPET * 0.5
	_guard(pose * Vector3(rail, CURB, inset), pose * Vector3(rail, rise + CURB, -inset))
	var low := Vector3(-outer + 0.14, 0.96, half)
	_pieces(StairPieces.wall_rail(low, low + Vector3(0, rise, -half * 2.0), Vector3(-0.14, 0, 0)), pose)
	_paint(pose * Vector3(-outer, 0, half), pose * Vector3(-outer, rise, -half))
	if hung: return
	# The band on the parapet stops where the wall itself is lower.
	var top := base + WAINSCOT
	var band: Array[Vector3] = [Vector3(0, base + SKIRTING, half), Vector3(0, base + SKIRTING, -half), Vector3(0, top, -half)]
	if top > CURB: band.append_array([Vector3(0, top, half - (top - CURB) / rise * half * 2.0), Vector3(0, CURB, half)])
	else: band.append(Vector3(0, top, half))
	_batches[Surface.PAINT]._face(pose, Vector3(-inner + PARAPET + 0.008, 0, 0), band, Vector3.RIGHT, 0.9)


## Closes the space under a flight at its high end.
func _end_wall(pose: Transform3D, outer: float, inner: float, half: float, rise: float, base: float) -> void:
	var height := rise - SLAB - base
	_box(Vector3(-(outer + inner) * 0.5, base + height * 0.5, -half + 0.06), Vector3(outer - inner, height, 0.12), Surface.CONCRETE, pose)
	_paint(pose * Vector3(-outer, base, -half), pose * Vector3(-inner, base, -half), pose.basis * Vector3.FORWARD)


## The open edge of an upper landing: a beam with a curb, railed from the newel
## at the head of the flight to the wall.
func _balcony(level: float, z: float, newel: float, wall: float) -> void:
	var toward := signf(wall - newel)
	var from := newel + toward * PARAPET * 0.5
	var drop := SLAB + 0.2
	_box(Vector3((from + wall) * 0.5, level + (CURB - drop) * 0.5, z), Vector3(absf(wall - from), CURB + drop, PARAPET), Surface.CONCRETE)
	_guard(Vector3(newel, level + CURB, z), Vector3(wall - toward * 0.08, level + CURB, z))


func _shell() -> void:
	var size := Vector3(footprint.x, 0.25, footprint.y)
	_box(Vector3(0, -0.125, 0), size, Surface.FLOOR)
	# A separate ceiling lets the playground's cutaway view hide it.
	var ceiling := MegashelterKit.Batch.new()
	ceiling.add_box(Transform3D.IDENTITY, Vector3(0, clear_height + 0.125, 0), size, 0.9)
	_add_mesh("Ceiling", ceiling.mesh(), MATERIALS[Surface.CONCRETE])
	_solid(Transform3D(Basis.IDENTITY, Vector3(0, clear_height + 0.125, 0)), size)
	for side in 4:
		var across := side % 2 == 0
		var turn := Basis(Vector3.UP, -PI * 0.5 * side)
		var pose := Transform3D(turn, turn * Vector3(0, 0, -(footprint.y if across else footprint.x) * 0.5))
		var span := footprint.x if across else _inner.y * 2.0
		var panels: Array[Rect2] = [Rect2(-span * 0.5, 0, span, clear_height)]
		for socket: PoiDoorSocket in get_node("DoorSockets").get_children():
			var local := pose.affine_inverse() * socket_transform(socket)
			if absf(local.origin.z) > 0.01 or local.basis.z.z < 0.99: continue
			var opening := Rect2(Vector2(local.origin.x - socket.opening.x * 0.5, local.origin.y), socket.opening)
			var cut: Array[Rect2] = []
			for panel in panels: cut.append_array(_around(panel, opening))
			panels = cut
			for edge: float in [-1, 1]:
				_box(Vector3(local.origin.x + edge * (socket.opening.x * 0.5 + 0.05), opening.position.y + 1.425, WALL + 0.03), Vector3(0.08, 2.85, 0.08), Surface.STEEL, pose, false)
			_box(Vector3(local.origin.x, opening.end.y + 0.04, WALL + 0.03), Vector3(socket.opening.x + 0.18, 0.08, 0.08), Surface.STEEL, pose, false)
		for panel in panels:
			var center := panel.get_center()
			_box(Vector3(center.x, center.y, WALL * 0.5), Vector3(panel.size.x, panel.size.y, WALL), Surface.CONCRETE, pose)


func _around(panel: Rect2, opening: Rect2) -> Array[Rect2]:
	if not panel.intersects(opening): return [panel]
	var hole := panel.intersection(opening)
	var parts: Array[Rect2] = []
	for part: Rect2 in [Rect2(panel.position, Vector2(hole.position.x - panel.position.x, panel.size.y)),
			Rect2(hole.end.x, panel.position.y, panel.end.x - hole.end.x, panel.size.y),
			Rect2(hole.position.x, panel.position.y, hole.size.x, hole.position.y - panel.position.y),
			Rect2(hole.position.x, hole.end.y, hole.size.x, panel.end.y - hole.end.y)]:
		if part.size.x > 0.001 and part.size.y > 0.001: parts.append(part)
	return parts


## A structural slab under a floor screed, over an area in x and z.
func _landing(level: float, area: Rect2) -> void:
	var middle := area.get_center()
	var center := Vector3(middle.x, level - SLAB * 0.5, middle.y)
	var size := Vector3(area.size.x, SLAB, area.size.y)
	_solid(Transform3D(Basis.IDENTITY, center), size)
	_box(center + Vector3.DOWN * 0.02, size - Vector3(0, 0.04, 0), Surface.CONCRETE, Transform3D.IDENTITY, false)
	_box(Vector3(center.x, level - 0.02, center.z), Vector3(size.x, 0.04, size.z), Surface.FLOOR, Transform3D.IDENTITY, false)


func _flight(low: Vector3, high: Vector3, width: float, pose := Transform3D.IDENTITY) -> void:
	var treads := roundi((high.y - low.y) / TREAD_RISE)
	_pieces(StairPieces.flight(low, high, width, treads, Surface.FLOOR, Surface.WORN_STEEL, NOSING), pose)
	# One ramp runs through the riser midpoints, so feet neither sink nor float.
	var half_run := Vector3(0, 0, (high.z - low.z) / treads * 0.5)
	var slope := StairPieces.slope(low, high)
	var center := (low + high) * 0.5 - half_run - slope.y * StairPieces.SLAB * 0.5
	_solid(pose * Transform3D(slope, center), Vector3(width, StairPieces.SLAB, low.distance_to(high)))
	_solid(pose * Transform3D(Basis.IDENTITY, high - half_run * 0.5 + Vector3.DOWN * 0.1), Vector3(width, 0.2, absf(half_run.z)))


## A concrete wall between two x positions with a convex outline in z and y,
## listed from the low z end over the top.
func _prism(pose: Transform3D, from: float, to: float, outline: Array[Vector2]) -> void:
	var points := PackedVector3Array()
	var batch := _batches[Surface.CONCRETE]
	for x: float in [from, to]:
		var face: Array[Vector3] = []
		for point in outline: face.append(Vector3(x, point.y, point.x))
		points.append_array(PackedVector3Array(face))
		batch._face(pose, Vector3.ZERO, face, Vector3.LEFT if x == from else Vector3.RIGHT, 0.9)
	for i in outline.size():
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		var quad: Array[Vector3] = [Vector3(from, a.y, a.x), Vector3(to, a.y, a.x), Vector3(to, b.y, b.x), Vector3(from, b.y, b.x)]
		batch._face(pose, Vector3.ZERO, quad, Vector3(0, b.x - a.x, a.y - b.y).normalized(), 0.9)
	var hull := ConvexPolygonShape3D.new()
	hull.points = points
	var shape := CollisionShape3D.new()
	shape.shape = hull
	shape.transform = pose
	_solids.add_child(shape)


func _guard(a: Vector3, b: Vector3) -> void:
	_pieces(StairPieces.balustrade(a, b, RAIL))
	var facing := Basis.looking_at((b - a).normalized(), Vector3.UP)
	_solid(Transform3D(facing, (a + b) * 0.5 + Vector3.UP * GUARD * 0.5), Vector3(0.085, GUARD, a.distance_to(b)))


## A wainscot between two points on a wall face, interrupted by doorways.
func _paint(a: Vector3, b: Vector3, inward := Vector3.ZERO) -> void:
	var along := Vector3(b.x - a.x, 0, b.z - a.z)
	var length := along.length()
	along /= length
	if inward == Vector3.ZERO:
		inward = Vector3(-signf(a.x), 0, 0) if absf(along.z) > 0.5 else Vector3(0, 0, -signf(a.z))
	var spans: Array[Vector2] = [Vector2(0, length)]
	for socket: PoiDoorSocket in get_node("DoorSockets").get_children():
		var door := socket_transform(socket)
		var offset := door.origin + door.basis.z * WALL - a
		if absf(offset.dot(inward)) > 0.02 or door.basis.z.dot(inward) < 0.99 or offset.y > WAINSCOT or offset.y + socket.opening.y < 0: continue
		var center := offset.dot(along)
		var cut: Array[Vector2] = []
		for span in spans:
			cut.append(Vector2(span.x, minf(span.y, center - socket.opening.x * 0.5)))
			cut.append(Vector2(maxf(span.x, center + socket.opening.x * 0.5), span.y))
		spans = cut
	# Steps hide the lower edge of a raking band.
	var foot := SKIRTING if is_equal_approx(a.y, b.y) else 0.0
	for span in spans:
		if span.y - span.x < 0.01: continue
		var from := a.lerp(b, span.x / length) + inward * 0.008
		var to := a.lerp(b, span.y / length) + inward * 0.008
		_batches[Surface.PAINT]._face(Transform3D.IDENTITY, Vector3.ZERO, [from + Vector3.UP * foot, to + Vector3.UP * foot, to + Vector3.UP * WAINSCOT, from + Vector3.UP * WAINSCOT], inward, 0.9)


## Feed and return pipes climb the corner of the turn.
func _risers(foot: Vector3) -> void:
	var pipes: Array[Dictionary] = []
	var height := clear_height - foot.y
	for line: Vector2 in [Vector2(-0.13, 0.065), Vector2(0.11, 0.042)]:
		var at := foot + Vector3(line.x, 0, 0)
		MegashelterInteriorKit.pipe(pipes, at, at + Vector3.UP * height, line.y)
		for y: float in [0.05, height * 0.34, height * 0.68, height - 0.1]:
			MegashelterInteriorKit.pipe(pipes, at + Vector3.UP * y, at + Vector3.UP * (y + 0.05), line.y + 0.024)
	_pieces(pipes)
	for y: float in [height * 0.34, height * 0.68]:
		_box(foot + Vector3(0, y - 0.03, -0.07), Vector3(0.48, 0.05, 0.14), Surface.STEEL, Transform3D.IDENTITY, false)
	_solid(Transform3D(Basis.IDENTITY, foot + Vector3.UP * height * 0.5), Vector3(0.42, height, 0.24))


func _pieces(pieces: Array[Dictionary], pose := Transform3D.IDENTITY) -> void:
	for piece in pieces: _batches[piece.material].add_piece(pose, piece)


func _box(at: Vector3, size: Vector3, surface: Surface, pose := Transform3D.IDENTITY, solid := true) -> void:
	_batches[surface].add_box(pose, at, size, 0.9)
	if solid: _solid(pose * Transform3D(Basis.IDENTITY, at), size)


func _solid(pose: Transform3D, size: Vector3) -> void:
	var box := BoxShape3D.new()
	box.size = size
	var shape := CollisionShape3D.new()
	shape.shape = box
	shape.transform = pose
	_solids.add_child(shape)


func _add_mesh(label: String, mesh: Mesh, material: Material) -> void:
	var visual := MeshInstance3D.new()
	visual.name = label
	visual.mesh = mesh
	visual.material_override = material
	_visuals.add_child(visual)
