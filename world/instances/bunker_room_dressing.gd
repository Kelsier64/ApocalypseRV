extends RefCounted
## Overhead services, ceiling ribs, loose cables and fallen concrete, seeded per room.
## Visual only: rigid parts stay above the tallest monster and debris stays ankle high.

const Rules := preload("res://world/poi_kit/poi_furniture_placement_rules.gd")
const STEEL := preload("res://world/poi_kit/materials/bunker/v2/steel.tres")
## Lowest rigid part anywhere, above the Raker's 2.62 m capsule.
const HEADROOM := 2.68
const CABLE_LOW := 2.1
const GALVANIZED := Color("717e78")
const CAST := Color("505956")
const LAGGING := Color("8d8772")
const PAINTED := Color("536560")
const OXIDE := Color("7a4a33")
const RUBBER := Color("23282a")
const CONCRETE := Color("77776d")

## Overhead runs per room purpose, tried in order. Corridors carry the most.
const CORRIDOR := ["duct", "pipes", "pipe", "pipe", "cables"]
const RUNS := {
	&"small_01": ["pipe", "cables"],
	&"small_02": ["pipes", "cables"],
	&"small_03": ["duct", "pipe"],
	&"medium_01": ["duct", "pipe", "cables"],
	&"medium_02": ["duct", "pipe", "pipe"],
	&"large_01": ["pipes", "duct", "cables", "pipe"],
	&"large_02": ["duct", "pipes", "pipes", "cables"],
	&"hall_01": ["duct", "cables", "duct", "cables", "pipe"],
	&"hall_02": ["duct", "pipes", "pipes", "duct", "pipe"],
	&"hall_03": ["duct", "pipes", "cables", "duct"],
	&"entry": ["duct", "pipe"],
}

static var _finish: StandardMaterial3D
var _rng := RandomNumberGenerator.new()
var _room: PoiRoom
var _half: Vector2
var _top: float
## Lowest underside for a run through the whole room, clear of its door openings.
var _under := HEADROOM
var _doors: Array[AABB] = []
## Fittings hung from the ceiling, tall furniture, wall services and hazards.
var _taken: Array[AABB] = []
var _low: Array[AABB] = []


static func furnish(room: PoiRoom, layout_seed: int) -> void:
	# The stairwell is open through two floors and keeps its authored fittings.
	if room.room_id == &"stairs": return
	new()._build(room, layout_seed)


func _build(room: PoiRoom, layout_seed: int) -> void:
	_room = room
	_rng.seed = ("bunker-dressing-v1:%d:%s" % [layout_seed, room.name]).sha256_text().substr(0, 15).hex_to_int()
	_half = room.footprint * 0.5
	_top = room.clear_height
	_survey()
	var corridor := room.clear_height < 3.3
	if corridor: _ribs()
	var parts := PropMesh.new()
	var runs: Array = RUNS.get(room.room_id, CORRIDOR)
	for kind: String in runs:
		# Seeds drop some runs, so two copies of a room differ overhead.
		if _rng.randf() < 0.22: continue
		match kind:
			"duct": _duct(parts)
			"pipes": _pipes(parts, _rng.randi_range(2, 4))
			"pipe": _pipes(parts, 1)
			"cables": _cables(parts)
	_attach(parts, "OverheadRuns", _steel())
	# Loose parts keep their own bounds, so door and walkway checks see them where they are.
	for i in _rng.randi_range(0, 2 if corridor else 3):
		var cable := PropMesh.new()
		_dangle(cable)
		_attach(cable, "OverheadCable", _steel())
	for i in _rng.randi_range(0, 2 + int(_half.x * _half.y / 14.0)):
		var pile := PropMesh.new()
		_debris(pile)
		_attach(pile, "Debris", PropMesh.material())


func _attach(parts: PropMesh, title: String, material: Material) -> void:
	if parts.is_empty(): return
	var visual := MeshInstance3D.new()
	visual.name = title
	parts.st.index()
	visual.mesh = parts.st.commit()
	visual.material_override = material
	_room.get_node("Visuals").add_child(visual, true)


static func _steel() -> StandardMaterial3D:
	if _finish == null:
		_finish = STEEL.duplicate()
		_finish.albedo_color = Color.WHITE
		_finish.vertex_color_use_as_albedo = true
		_finish.vertex_color_is_srgb = true
	return _finish


func _survey() -> void:
	var geometry := Rules.room_geometry(_room)
	for door in geometry.doorways:
		_doors.append(door.pose * door.volume(0.0))
		# Grilles, straps and flanges hang a little below their run.
		_under = maxf(_under, door.opening.y + 0.03)
	var hung: Array[AABB] = []
	for node in _room.get_node("Visuals").get_children():
		var part := node as MeshInstance3D
		if part == null or part.mesh == null or part.is_queued_for_deletion(): continue
		var title := str(part.name)
		if ["Wall", "Paint", "Lintel", "Jamb", "Header", "Floor", "LowerWall"].any(func(prefix): return title.begins_with(prefix)): continue
		var box := part.transform * part.get_aabb()
		if title.begins_with("Beam"): _top = minf(_top, box.position.y)
		elif title.begins_with("Ceiling") and box.size.x > _half.x: continue
		elif title.begins_with("Lamp"): hung.append(box.grow(0.18))
		else: hung.append(box)
	for node in _room.get_children() + _room.get_node("Furnishings").get_children():
		var model := node as Node3D
		if model == null: continue
		var placement := Rules.data_for(model)
		if placement != null:
			hung.append(model.transform * placement.bounds)
			if model is BunkerHazard and model.kind != BunkerHazard.Kind.COLLAPSE: _low.append(model.bypass_box(model.transform))
		elif str(model.name).begins_with("Services_"):
			hung.append(model.transform * model.get_aabb())
			for extra: MeshInstance3D in model.get_children(): hung.append(model.transform * extra.transform * extra.get_aabb())
	for box in hung:
		if box.end.y > CABLE_LOW: _taken.append(box)
		if box.position.y < 0.3: _low.append(box)


func _free(box: AABB) -> bool:
	return not _taken.any(func(other: AABB): return other.intersects(box))


## Find an x for a run spanning the room's length, or NAN when the ceiling is full.
func _lane(width: float, top: float, height: float) -> float:
	var limit := _half.x - 0.32 - width * 0.5
	for i in 24:
		var x := _rng.randf_range(-limit, limit)
		var box := AABB(Vector3(x - width * 0.5, top - height, -_half.y), Vector3(width, height, _half.y * 2))
		if not _free(box): continue
		_taken.append(box.grow(0.04))
		return x
	return NAN


func _hanger(parts: PropMesh, x: float, z: float, width: float, under: float) -> void:
	for side: float in [-0.5, 0.5]:
		var at := Vector3(x + side * width, (under + _room.clear_height) * 0.5, z)
		parts.box(Vector3(0.018, _room.clear_height - under, 0.03), Transform3D(Basis.IDENTITY, at), CAST)
	parts.box(Vector3(width + 0.05, 0.022, 0.045), Transform3D(Basis.IDENTITY, Vector3(x, under - 0.006, z)), CAST)


func _duct(parts: PropMesh) -> void:
	var width := _rng.randf_range(0.36, 0.62) if _half.x > 1.6 else _rng.randf_range(0.28, 0.4)
	var top := _top - _rng.randf_range(0.02, 0.10)
	var height := minf(_rng.randf_range(0.24, 0.40), top - _under)
	if height < 0.1: return
	var x := _lane(width, top, height)
	if is_nan(x): return
	var y := top - height * 0.5
	var tint: Color = [GALVANIZED, PAINTED, GALVANIZED.darkened(0.25)][_rng.randi() % 3]
	# One section may have been cut out or have dropped, leaving an open end.
	var missing := _rng.randi_range(1, 5) if _rng.randf() < 0.35 else -1
	var z := -_half.y + 0.1
	var index := 0
	while z < _half.y - 0.1:
		var length := minf(_rng.randf_range(1.15, 1.5), _half.y - 0.1 - z)
		if index != missing:
			var shade := tint.darkened(_rng.randf_range(0.0, 0.18))
			parts.box(Vector3(width, height, length), Transform3D(Basis.IDENTITY, Vector3(x, y, z + length * 0.5)), shade)
			parts.box(Vector3(width + 0.05, height + 0.05, 0.045), Transform3D(Basis.IDENTITY, Vector3(x, y, z + 0.022)), OXIDE if _rng.randf() < 0.25 else tint.lightened(0.12))
			if length > 0.9 and _rng.randf() < 0.4: _grille(parts, Vector3(x, top - height, z + length * 0.5), width * 0.7)
			if index % 2 == 0: _hanger(parts, x, z + length * 0.4, width, top - height)
		z += length
		index += 1


func _grille(parts: PropMesh, at: Vector3, width: float) -> void:
	parts.box(Vector3(width, 0.016, 0.34), Transform3D(Basis.IDENTITY, at), RUBBER)
	for i in 6:
		parts.box(Vector3(width, 0.012, 0.022), Transform3D(Basis(Vector3.RIGHT, 0.5), at + Vector3(0, -0.012, -0.14 + i * 0.056)), GALVANIZED)


func _pipes(parts: PropMesh, count: int) -> void:
	var radii: Array[float] = []
	var width := 0.0
	var largest := 0.0
	for i in count:
		var radius := _rng.randf_range(0.032, 0.07) if count > 1 else _rng.randf_range(0.05, 0.10)
		radii.append(radius)
		width += radius * 2 + 0.05
		largest = maxf(largest, radius)
	var top := _top - _rng.randf_range(0.03, 0.12)
	if top - largest * 2 < _under: top = _top - 0.02
	if top - largest * 2 < _under: return
	var x := _lane(width, top, largest * 2 + 0.03)
	if is_nan(x): return
	var at := x - width * 0.5
	for radius in radii:
		at += radius + 0.025
		_pipe(parts, Vector3(at, top - largest * 2 + radius, 0), radius)
		at += radius + 0.025
	var z := -_half.y + _rng.randf_range(0.5, 1.2)
	while z < _half.y - 0.3:
		_hanger(parts, x, z, width, top - largest * 2)
		z += _rng.randf_range(1.7, 2.4)


func _pipe(parts: PropMesh, at: Vector3, radius: float) -> void:
	var tint: Color = [CAST, PAINTED, OXIDE, LAGGING][_rng.randi() % 4]
	var start := Vector3(at.x, at.y, -_half.y + 0.1)
	var end := Vector3(at.x, at.y, _half.y - 0.1)
	var gap := _rng.randf_range(0.25, 0.75) if _rng.randf() < 0.2 else -1.0
	if gap > 0.0:
		# A length has rusted through and gone.
		var middle := start.lerp(end, gap)
		var half_gap := Vector3(0, 0, _rng.randf_range(0.3, 0.7))
		parts.limb(start, middle - half_gap, radius, radius, tint, 10, RUBBER)
		parts.limb(middle + half_gap, end, radius, radius, tint, 10, RUBBER)
	else:
		parts.limb(start, end, radius, radius, tint, 10)
	var z := start.z + _rng.randf_range(0.6, 1.6)
	while z < end.z - 0.2:
		if gap < 0.0 or absf(z - lerpf(start.z, end.z, gap)) > 0.8:
			var band := Vector3(at.x, at.y, z)
			parts.limb(band, band + Vector3(0, 0, 0.05), radius + 0.016, radius + 0.016, OXIDE if _rng.randf() < 0.5 else CAST, 10)
		z += _rng.randf_range(1.4, 2.3)


func _cables(parts: PropMesh) -> void:
	var width := _rng.randf_range(0.10, 0.2)
	var x := _lane(width, _top, 0.16)
	if is_nan(x): return
	for i in _rng.randi_range(2, 4):
		var lane := x + _rng.randf_range(-0.5, 0.5) * width
		var z := -_half.y + 0.1
		while z < _half.y - 0.1:
			var next := minf(z + _rng.randf_range(1.1, 2.0), _half.y - 0.1)
			parts.wire(Vector3(lane, _top - 0.03, z), Vector3(lane, _top - 0.03, next), _rng.randf_range(0.02, 0.12), 0.02, RUBBER, 6)
			z = next


## A cable torn from its clips: a low loop or a bare end.
func _dangle(parts: PropMesh) -> void:
	for attempt in 8:
		var from := Vector3(_rng.randf_range(-1, 1) * (_half.x - 0.45), _room.clear_height, _rng.randf_range(-1, 1) * (_half.y - 0.5))
		var turn := _rng.randf_range(0.0, TAU)
		var to := from + Vector3(cos(turn), 0, sin(turn)) * _rng.randf_range(0.7, 1.9)
		if absf(to.x) > _half.x - 0.4 or absf(to.z) > _half.y - 0.4: continue
		var drop := _rng.randf_range(0.25, 0.8)
		drop = minf(drop, _room.clear_height - CABLE_LOW - 0.08)
		var span := AABB(from, Vector3.ZERO).expand(to).expand(from + Vector3.DOWN * drop).grow(0.05)
		if not _free(span) or _doors.any(func(door: AABB): return door.intersects(span)): continue
		_taken.append(span)
		if _rng.randf() < 0.5:
			parts.wire(from, to, drop, 0.022, RUBBER, 10)
		else:
			var bend := from + Vector3(cos(turn) * 0.08, -drop * 0.6, sin(turn) * 0.08)
			var tip := from + Vector3(cos(turn) * 0.03, -drop, sin(turn) * 0.03)
			parts.limb(from, bend, 0.011, 0.011, RUBBER, 5)
			parts.limb(bend, tip, 0.011, 0.011, RUBBER, 5)
			parts.limb(tip, tip + Vector3(0.012, -0.05, 0.006), 0.004, 0.003, OXIDE, 4)
		return


## Concrete ribs make a passage read lower without taking headroom from a door.
func _ribs() -> void:
	var parts := PropMesh.new()
	var shallow := PropMesh.new()
	var deepest := _room.clear_height - HEADROOM - _rng.randf_range(0.0, 0.06)
	var width := _rng.randf_range(0.2, 0.3)
	var spacing := _rng.randf_range(1.5, 2.3)
	var count := maxi(1, int((_half.y * 2 - 1.0) / spacing))
	for i in count:
		var z := (i - (count - 1) * 0.5) * spacing
		# Ribs over a doorway's approach stay above its opening.
		var by_door := _doors.any(func(door: AABB): return z + width > door.position.z and z - width < door.end.z)
		var depth := minf(deepest, _room.clear_height - _doors[0].end.y - 0.005) if by_door else deepest
		var box := AABB(Vector3(-_half.x + 0.05, _room.clear_height - depth, z - width * 0.5), Vector3(_half.x * 2 - 0.1, depth, width))
		# Pipes and trays pass through a rib. Lamps and side doors do not.
		if _lamp_at(box) or _side_door(z, width): continue
		(shallow if by_door else parts).box(box.size, Transform3D(Basis.IDENTITY, box.get_center()), Color.WHITE)
	var material: Material
	for node in _room.get_node("Visuals").get_children():
		if node is MeshInstance3D and str(node.name).begins_with("Wall"):
			material = node.get_active_material(0)
			break
	_attach(parts, "OverheadRibs", material)
	_attach(shallow, "OverheadRibs", material)


func _lamp_at(box: AABB) -> bool:
	return _room.get_node("Visuals").get_children().any(func(node: Node):
		return node is MeshInstance3D and str(node.name).begins_with("Lamp") and (node.transform * node.get_aabb()).grow(0.12).intersects(box))


func _side_door(z: float, width: float) -> bool:
	return _doors.any(func(door: AABB): return absf(door.get_center().x) > 0.3 and z + width > door.position.z and z - width < door.end.z)


## Chips below a wall that has shed them.
func _debris(parts: PropMesh) -> void:
	var along_z := _rng.randf() < _half.y / (_half.x + _half.y)
	var side := -1.0 if _rng.randf() < 0.5 else 1.0
	var reach := _half.y if along_z else _half.x
	var out := (_half.x if along_z else _half.y) - 0.35
	var at := _rng.randf_range(-reach + 0.6, reach - 0.6)
	var center := Vector3(side * out, 0, at) if along_z else Vector3(at, 0, side * out)
	var inward := Vector3(-side, 0, 0) if along_z else Vector3(0, 0, -side)
	var along := Vector3(0, 0, 1) if along_z else Vector3(1, 0, 0)
	for i in _rng.randi_range(9, 26):
		# Most of it lies against the skirting and a few pieces roll out.
		var spot := center + inward * absf(_rng.randfn(0.0, 0.22)) + along * clampf(_rng.randfn(0.0, 0.32), -0.45, 0.45)
		var size := lerpf(0.018, 0.11, pow(_rng.randf(), 2.6))
		var box := AABB(spot - Vector3(size, 0, size), Vector3(size * 2, 0.12, size * 2))
		if _low.any(func(other: AABB): return other.intersects(box)) or _doors.any(func(door: AABB): return door.intersects(box)): continue
		var bulk := Vector3(size * _rng.randf_range(0.8, 1.5), size * _rng.randf_range(0.4, 0.8), size)
		var turned := Basis.from_euler(Vector3(_rng.randf_range(-0.25, 0.25), _rng.randf_range(0, TAU), _rng.randf_range(-0.25, 0.25)))
		parts.jagged(bulk, Transform3D(turned, spot + Vector3.UP * bulk.y * 0.4), CONCRETE.darkened(_rng.randf_range(0.1, 0.45)), _rng, 0.16)
