extends RefCounted
## Room-local, visual-only connections. +Z points away from the service wall.
## Use the fitted device as the datum so its animated parts and emitters stay put.

const Rules := preload("res://world/poi_kit/poi_furniture_placement_rules.gd")
const JUNCTION := preload("res://assets/models/bunker_fittings/junction_box.res")
const BLEED := preload("res://assets/models/bunker_fittings/oxide_streak.res")
const STEEL := Color("717e78")
const CAST := Color("505956")
const EDGE := Color("9b9c8a")
const OXIDE := Color("90573b")
const DARK := Color("303835")
const ENAMEL := Color("536560")

static var _finish: StandardMaterial3D
var _parts := PropMesh.new()
var _limits: Array[AABB] = []
var _top: float
var _wall: float
var _run := MeshInstance3D.new()


static func furnish(room: PoiRoom) -> void:
	var fixtures: Array[Node] = room.get_node("Furnishings").get_children().filter(
		func(node): return node is BunkerFacilityProp or node is BunkerGenerator or node.scene_file_path.ends_with("/terminal_screen.tscn"))
	for child in room.get_children():
		if child is BunkerHazard and child.kind in [BunkerHazard.Kind.STEAM, BunkerHazard.Kind.WATER]:
			fixtures.append(child)
	_connect(room, fixtures)


## A feed for one fixture that was mounted after the others.
static func connect_late(room: PoiRoom, fixture: Node3D) -> void:
	_connect(room, [fixture])


static func _connect(room: PoiRoom, fixtures: Array[Node]) -> void:
	if fixtures.is_empty(): return
	var geometry := Rules.room_geometry(room)
	for door in geometry.doorways:
		geometry.obstacles.append(door.pose * door.volume(0.0))
	for child in room.get_children():
		if child is BunkerHazard:
			geometry.obstacles.append(child.transform * Rules.data_for(child).bounds)
		elif child is MeshInstance3D and child.name.begins_with("Services_"):
			geometry.obstacles.append(child.transform * child.get_aabb())
	for fixture: Node3D in fixtures:
		var pose := fixture.transform
		if fixture.get_parent() != room: pose = fixture.get_parent().transform * pose
		var run := new()._build(fixture, pose, geometry)
		room.add_child(run, true)
		geometry.obstacles.append(pose * run.get_aabb())
		for extra: MeshInstance3D in run.get_children():
			geometry.obstacles.append(pose * extra.transform * extra.get_aabb())


func _build(source: Node3D, pose: Transform3D, geometry: Rules.RoomGeometry) -> MeshInstance3D:
	_run.name = "Services_" + source.name
	_run.transform = pose
	var local := pose.affine_inverse()
	_top = geometry.ceiling_y - pose.origin.y
	var bounds := Rules.data_for(source).bounds
	_wall = bounds.position.z
	for box in geometry.obstacles:
		var obstacle := local * box
		if not obstacle.is_equal_approx(bounds): _limits.append(obstacle)
	if source is BunkerFacilityProp:
		match source.kind:
			BunkerFacilityProp.Kind.PIPE: _plumbing(Vector3(0.27, 0.10, 0.005), 0.068)
			BunkerFacilityProp.Kind.FAN: _vent(bounds)
			BunkerFacilityProp.Kind.SPEAKER: _feed(Vector3(0.143, 0.232, -0.031))
	elif source is BunkerHazard:
		if source.kind == BunkerHazard.Kind.STEAM: _plumbing(Vector3(0.51, 0.16, 0.17), 0.09)
		else: _feed(Vector3(-0.45, 1.02, 0.07))
	elif source is BunkerAlarmBox: _feed(Vector3(-0.07, bounds.end.y - 0.01, -0.01))
	elif source is BunkerAlarmSensor: _feed(Vector3(-0.04, bounds.end.y - 0.01, -0.03))
	elif source is BunkerGenerator:
		# A column can project from the wall directly behind the generator.
		_wall = -geometry.footprint.length()
		for wall in geometry.walls:
			var face := local * wall
			if face.end.z < 0 and face.position.x <= 0 and face.end.x >= 0 and face.end.y > 1.0:
				_wall = maxf(_wall, face.end.z)
		_generator()
	else:
		_feed(Vector3(0.15, bounds.end.y - 0.01, _wall + 0.055))
	if _finish == null:
		_finish = preload("res://world/poi_kit/materials/bunker/v2/steel.tres").duplicate()
		_finish.albedo_color = Color.WHITE
		_finish.vertex_color_use_as_albedo = true
		_finish.vertex_color_is_srgb = true
	_parts.st.index()
	_run.mesh = _parts.st.commit()
	_run.mesh.surface_set_material(0, _finish)
	return _run


## Sweep a rectangular cross-section along one local axis up to the first obstruction.
func _reach(start: Vector3, direction: Vector3, half: Vector3, length: float) -> float:
	var axis := direction.abs().max_axis_index()
	var sweep := AABB(start - half, half * 2).expand(start + length * direction)
	for box in _limits:
		if not box.intersects(sweep): continue
		var edge := box.position[axis] if direction[axis] > 0 else box.end[axis]
		length = minf(length, (edge - start[axis]) * direction[axis])
	return maxf(0, length)


func _box(center: Vector3, size: Vector3, color: Color) -> void:
	_parts.box(size, Transform3D(Basis.IDENTITY, center), color)


func _tube(a: Vector3, b: Vector3, radius: float, color: Color) -> void:
	_parts.limb(a, b, radius, radius, color, 12 if radius > 0.04 else 8)


func _band(center: Vector3, axis: Vector3, radius: float, color: Color, width := 0.045) -> void:
	_tube(center - axis * width * 0.5, center + axis * width * 0.5, radius, color)


## Quarter bend with its first ring tangent to the incoming pipe.
func _bend(start: Vector3, incoming: Vector3, outgoing: Vector3, turn: float, radius: float) -> Vector3:
	var side := incoming.cross(outgoing)
	var center := start + outgoing * turn
	var previous := PackedVector3Array()
	var end := start
	for i in 7:
		var radial := -outgoing.rotated(side, i * PI / 12.0)
		end = center + radial * turn
		var ring := PackedVector3Array()
		for j in 12:
			var angle := j * TAU / 12
			ring.append(end + (side * cos(angle) + radial * sin(angle)) * radius)
		if i > 0:
			for j in 12:
				var k := (j + 1) % 12
				var normal := (ring[j] + ring[k] - 2.0 * end).normalized()
				_parts.quad(previous[j], previous[k], ring[k], ring[j], normal, CAST)
		previous = ring
	return end


func _plumbing(port: Vector3, radius: float) -> void:
	var collar := radius + 0.016
	for sign_x: float in [-1.0, 1.0]:
		var out := Vector3.RIGHT * sign_x
		var start := Vector3(port.x * sign_x, port.y, port.z)
		var reach := _reach(start, out, Vector3(0, collar, collar), 2.2)
		var turn := radius * 1.45
		var length := maxf(0, reach - turn - collar - 0.035)
		var corner := start + out * length
		var riser := corner + out * turn
		var rise := _reach(riser, Vector3.UP, Vector3(collar, 0, collar), _top - port.y)
		if reach < turn + collar + 0.025 or rise < turn + collar + (port.z - _wall) + 0.10:
			# A jamb or cabinet is too close for an elbow. Seat the end in a wall manifold.
			var depth := port.z - _wall + radius
			_box(Vector3(start.x, start.y, _wall + depth / 2), Vector3(0.105, collar * 2.2, depth), ENAMEL)
			_band(start - out * 0.051, out, collar, OXIDE)
			continue
		_tube(start, corner, radius, CAST)
		_band(start, out, collar, STEEL)
		if length > 0.55:
			var mid := start.lerp(corner, 0.55)
			_band(mid, out, collar, OXIDE, 0.07)
			_box(Vector3(mid.x, mid.y, _wall + (mid.z - _wall) / 2), Vector3(0.052, 0.19, mid.z - _wall), STEEL)
		var elbow := _bend(corner, out, Vector3.UP, turn, radius)
		var end := riser + Vector3.UP * rise
		# Return into the wall below an obstruction rather than terminating on a cabinet.
		if end.y < _top - 0.01:
			end.y -= collar + (port.z - _wall)
			var socket := _bend(end, Vector3.UP, Vector3.FORWARD, port.z - _wall, radius)
			_band(socket + Vector3.BACK * 0.02, Vector3.BACK, collar, OXIDE, 0.04)
		_tube(elbow, end, radius, CAST)
		_band(elbow + Vector3.UP * 0.04, Vector3.UP, collar, EDGE)
		_band(end - Vector3.UP * 0.04, Vector3.UP, collar, STEEL, 0.08)
		if rise > 0.85:
			var support := elbow.lerp(end, 0.46)
			_band(support, Vector3.UP, collar, OXIDE, 0.075)
			_box(Vector3(support.x, support.y, (port.z + _wall) / 2), Vector3(0.15, 0.055, port.z - _wall), STEEL)
	var stain := MeshInstance3D.new()
	stain.name = "Seepage"
	stain.mesh = BLEED
	stain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	stain.scale = Vector3(0.38, 0.85, 1)
	stain.position = Vector3(-0.08, -0.31, _wall + 0.018)
	_run.add_child(stain)


func _vent(bounds: AABB) -> void:
	var base := bounds.end.y
	var height := _reach(Vector3(0, base, 0.043), Vector3.UP, Vector3(0.33, 0, 0.129), _top - base)
	# Folded sheet-metal trunk with crimped edges and a flanged transition at the grille.
	_box(Vector3(0, base + height / 2, 0.035), Vector3(0.60, height, 0.22), STEEL)
	for x: float in [-0.295, 0.295]:
		_box(Vector3(x, base + height / 2, 0.142), Vector3(0.018, height, 0.027), EDGE)
	for y: float in [base, base + height - 0.024]:
		_box(Vector3(0, y, 0.037), Vector3(0.65, 0.048, 0.25), ENAMEL)
		_box(Vector3(0, y, 0.166), Vector3(0.63, 0.012, 0.012), EDGE)
	if height > 0.45:
		_branches(base + height - 0.245)
		for y in 2:
			_parts.beam(Vector3(-0.28, base + 0.06 + y * (height - 0.14), 0.146),
				Vector3(0.28, base + height - 0.08 - y * (height - 0.14), 0.146), 0.013, 0.013, STEEL)
	# The motor conduit follows the casing to the duct flange.
	_tube(Vector3(0.32, 0.08, 0.068), Vector3(0.32, base, 0.068), 0.017, DARK)
	_box(Vector3(0.316, 0.12, 0.068), Vector3(0.064, 0.12, 0.068), ENAMEL)


## A high-level return duct ends in a recessed louvred intake on the same wall.
func _branches(y: float) -> void:
	for side: float in [-1.0, 1.0]:
		var origin := Vector3(0.30 * side, y, 0.037)
		var out := Vector3.RIGHT * side
		var length := _reach(origin + Vector3.BACK * 0.025, out, Vector3(0, 0.195, 0.135), 3.6) - 0.05
		if length < 0.82: continue
		_box(origin + out * length / 2, Vector3(length, 0.335, 0.20), STEEL)
		var sections := ceili((length - 0.49) / 1.05)
		for i in sections + 1:
			var rib := origin + out * (0.035 + (length - 0.54) * i / sections)
			_box(rib, Vector3(0.042, 0.37, 0.248), ENAMEL)
			_box(rib + Vector3.BACK * 0.126, Vector3(0.012, 0.36, 0.008), EDGE)
		var intake := origin + out * (length - 0.23)
		_box(intake, Vector3(0.46, 0.374, 0.25), ENAMEL)
		_box(intake + Vector3.BACK * 0.127, Vector3(0.40, 0.29, 0.012), DARK)
		for i in 6:
			_box(intake + Vector3(0, 0.119 - i * 0.047, 0.14), Vector3(0.40, 0.016, 0.036), STEEL)


func _feed(port: Vector3) -> void:
	var rise := _reach(port, Vector3.UP, Vector3(0.035, 0, 0.027), _top - port.y)
	var end := port + Vector3.UP * rise
	_tube(port, end, 0.02, STEEL)
	_band(port + Vector3.UP * 0.04, Vector3.UP, 0.028, OXIDE, 0.07)
	if rise > 0.55:
		_junction(end - Vector3.UP * 0.26)
	else:
		_band(end - Vector3.UP * 0.035, Vector3.UP, 0.033, DARK, 0.07)
	if rise > 1.0:
		var tie := port.lerp(end, 0.4)
		_box(Vector3(tie.x, tie.y, (_wall + tie.z) * 0.5), Vector3(0.09, 0.04, tie.z - _wall), ENAMEL)
		_band(tie, Vector3.UP, 0.027, EDGE)


func _junction(point: Vector3) -> void:
	var box := MeshInstance3D.new()
	box.name = "Junction"
	box.mesh = JUNCTION
	box.rotation.y = -PI / 2
	box.scale *= 0.55
	var bounds := box.transform * box.get_aabb()
	box.position = Vector3(point.x, point.y, _wall) - Vector3(bounds.get_center().x, bounds.get_center().y, bounds.position.z)
	var occupied := box.transform * box.get_aabb()
	for obstacle in _limits:
		if obstacle.intersects(occupied.grow(-0.015)):
			box.free()
			return
	_run.add_child(box)


func _generator() -> void:
	var stack := Vector3(0.075, 1.015, -0.12)
	var bend := stack + Vector3.UP * 0.30
	_tube(stack, bend, 0.032, CAST)
	var elbow := _bend(bend, Vector3.UP, Vector3.FORWARD, 0.11, 0.032)
	var end := Vector3(elbow.x, elbow.y, _wall)
	_tube(elbow, end, 0.032, CAST)
	_band(end + Vector3.BACK * 0.025, Vector3.BACK, 0.084, OXIDE)
	var socket := Vector3(0.34, 0.39, -0.14)
	var feed := Vector3(socket.x, socket.y, _wall + 0.07)
	_parts.wire(socket, feed, 0.09, 0.04, DARK)
	_feed(feed)
